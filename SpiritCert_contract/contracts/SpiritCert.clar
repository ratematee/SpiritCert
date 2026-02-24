;; title: SpiritCert
;; version: 1.0.0
;; summary: NFT-based authentication and age-verification compliance for alcoholic beverage batches.
;; description: Mints NFTs for alcoholic beverage batches, anchoring authentication data
;;   (distillery, ABV, provenance, IPFS hash) and providing an on-chain age-verification
;;   compliance derivative via authorised verifier records.

;; ===========================
;; SIP-009 NFT Trait
;; ===========================

(define-trait nft-trait
  (
    (get-last-token-id () (response uint uint))
    (get-token-uri (uint) (response (optional (string-ascii 256)) uint))
    (get-owner (uint) (response (optional principal) uint))
    (transfer (uint principal principal) (response bool uint))
  )
)

;; ===========================
;; Constants
;; ===========================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED     (err u100))
(define-constant ERR-NOT-FOUND          (err u101))
(define-constant ERR-ALREADY-EXISTS     (err u102))
(define-constant ERR-INVALID-PARAMS     (err u103))
(define-constant ERR-TOKEN-NOT-FOUND    (err u104))
(define-constant ERR-NOT-OWNER          (err u105))
(define-constant ERR-BATCH-REVOKED      (err u106))
(define-constant ERR-ALREADY-VERIFIED   (err u107))
(define-constant ERR-VERIFIER-NOT-FOUND (err u108))
(define-constant ERR-MINT-LIMIT-REACHED (err u109))

;; Alcohol by volume stored as basis points (e.g. 4000 = 40.00% ABV)
(define-constant MAX-ABV-BP u10000)  ;; 100.00% ceiling
(define-constant MIN-ABV-BP u10)     ;; 0.10% floor -- still classifies as alcoholic
(define-constant MAX-SUPPLY u1000000)

;; ===========================
;; Data Variables
;; ===========================

(define-data-var last-token-id uint u0)
(define-data-var contract-paused bool false)
(define-data-var base-uri (string-ascii 128) "https://spiritcert.io/meta/")

;; ===========================
;; Data Maps
;; ===========================

;; Core NFT ownership
(define-map token-owner
  { token-id: uint }
  { owner: principal }
)

;; Full batch certificate anchored to each token
(define-map batch-certificate
  { token-id: uint }
  {
    batch-id:          (string-ascii 64),   ;; unique human-readable batch identifier
    distillery:        (string-ascii 128),  ;; distillery or brewery name
    product-name:      (string-ascii 128),  ;; product / expression name
    spirit-type:       (string-ascii 64),   ;; e.g. "whisky", "gin", "rum", "beer"
    country-of-origin: (string-ascii 64),
    vintage-year:      uint,                ;; 0 when not applicable
    bottling-year:     uint,
    abv-basis-points:  uint,               ;; alcohol by volume in basis points
    batch-size:        uint,               ;; total units in this batch
    ipfs-hash:         (string-ascii 128), ;; IPFS CID of the off-chain certificate JSON
    minted-at-block:   uint,
    is-revoked:        bool
  }
)

;; Reverse lookup: batch-id string -> token-id (enforces global uniqueness)
(define-map batch-id-to-token
  { batch-id: (string-ascii 64) }
  { token-id: uint }
)

;; Authorised minters -- distilleries, certifying bodies
(define-map authorised-minters
  { minter: principal }
  {
    name:         (string-ascii 128),
    active:       bool,
    mints-issued: uint
  }
)

;; Authorised age-verification verifiers -- licensed retailers, regulators
(define-map authorised-verifiers
  { verifier: principal }
  {
    name:   (string-ascii 128),
    active: bool
  }
)

;; Age-verification compliance records.
;; Keyed by (token-id, verifier) -- each verifier records once per token;
;; subsequent calls from the same verifier overwrite the previous entry.
(define-map age-verification-records
  { token-id: uint, verifier: principal }
  {
    verified-at-block: uint,
    jurisdiction:      (string-ascii 64),  ;; ISO 3166-1 alpha-2 or regional code
    method:            (string-ascii 64),  ;; e.g. "ID-scan", "KYC-provider", "manual"
    compliant:         bool,
    notes:             (string-ascii 256)
  }
)

;; Single-token transfer approval (SIP-009 style)
(define-map token-approvals
  { token-id: uint }
  { approved: principal }
)

;; Per-owner operator approvals covering all tokens
(define-map operator-approvals
  { owner: principal, operator: principal }
  { approved: bool }
)

;; ===========================
;; Private Helpers
;; ===========================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-authorised-minter (who principal))
  (match (map-get? authorised-minters { minter: who })
    rec (get active rec)
    false
  )
)

(define-private (is-authorised-verifier (who principal))
  (match (map-get? authorised-verifiers { verifier: who })
    rec (get active rec)
    false
  )
)

(define-private (token-exists (token-id uint))
  (is-some (map-get? token-owner { token-id: token-id }))
)

(define-private (is-token-owner (token-id uint) (who principal))
  (match (map-get? token-owner { token-id: token-id })
    rec (is-eq (get owner rec) who)
    false
  )
)

(define-private (check-single-approval (token-id uint) (spender principal))
  (match (map-get? token-approvals { token-id: token-id })
    appr (is-eq (get approved appr) spender)
    false
  )
)

(define-private (check-operator-approved (token-id uint) (spender principal))
  (match (map-get? token-owner { token-id: token-id })
    rec (default-to
          false
          (get approved
            (map-get? operator-approvals { owner: (get owner rec), operator: spender })
          )
        )
    false
  )
)

;; ===========================
;; Admin Functions
;; ===========================

;; Pause or unpause minting and transfers
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (var-set contract-paused paused))
  )
)

;; Update the metadata base URI
(define-public (set-base-uri (new-uri (string-ascii 128)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (var-set base-uri new-uri))
  )
)

;; Register a new authorised minter
(define-public (register-minter (minter principal) (name (string-ascii 128)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (ok (map-set authorised-minters
      { minter: minter }
      { name: name, active: true, mints-issued: u0 }
    ))
  )
)

;; Deactivate a minter so they can no longer mint
(define-public (deactivate-minter (minter principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (match (map-get? authorised-minters { minter: minter })
      rec (ok (map-set authorised-minters
                { minter: minter }
                (merge rec { active: false })
              ))
      ERR-NOT-FOUND
    )
  )
)

;; Register a new authorised age-verification verifier
(define-public (register-verifier (verifier principal) (name (string-ascii 128)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (ok (map-set authorised-verifiers
      { verifier: verifier }
      { name: name, active: true }
    ))
  )
)

;; Deactivate a verifier
(define-public (deactivate-verifier (verifier principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (match (map-get? authorised-verifiers { verifier: verifier })
      rec (ok (map-set authorised-verifiers
                { verifier: verifier }
                (merge rec { active: false })
              ))
      ERR-NOT-FOUND
    )
  )
)

;; ===========================
;; Minting
;; ===========================

;; Mint a new batch certificate NFT.
;; Caller must be a registered, active minter.
;; Returns the newly assigned token-id.
(define-public (mint-batch-certificate
    (recipient         principal)
    (batch-id          (string-ascii 64))
    (distillery        (string-ascii 128))
    (product-name      (string-ascii 128))
    (spirit-type       (string-ascii 64))
    (country-of-origin (string-ascii 64))
    (vintage-year      uint)
    (bottling-year     uint)
    (abv-basis-points  uint)
    (batch-size        uint)
    (ipfs-hash         (string-ascii 128))
  )
  (let (
    (next-id (+ (var-get last-token-id) u1))
  )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorised-minter tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? batch-id-to-token { batch-id: batch-id })) ERR-ALREADY-EXISTS)
    (asserts! (> (len batch-id) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len distillery) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len product-name) u0) ERR-INVALID-PARAMS)
    (asserts! (>= abv-basis-points MIN-ABV-BP) ERR-INVALID-PARAMS)
    (asserts! (<= abv-basis-points MAX-ABV-BP) ERR-INVALID-PARAMS)
    (asserts! (> batch-size u0) ERR-INVALID-PARAMS)
    (asserts! (<= next-id MAX-SUPPLY) ERR-MINT-LIMIT-REACHED)

    ;; Assign ownership
    (map-set token-owner { token-id: next-id } { owner: recipient })

    ;; Store certificate data
    (map-set batch-certificate
      { token-id: next-id }
      {
        batch-id:          batch-id,
        distillery:        distillery,
        product-name:      product-name,
        spirit-type:       spirit-type,
        country-of-origin: country-of-origin,
        vintage-year:      vintage-year,
        bottling-year:     bottling-year,
        abv-basis-points:  abv-basis-points,
        batch-size:        batch-size,
        ipfs-hash:         ipfs-hash,
        minted-at-block:   stacks-block-height,
        is-revoked:        false
      }
    )

    ;; Store reverse lookup
    (map-set batch-id-to-token { batch-id: batch-id } { token-id: next-id })

    ;; Increment minter's issued count
    (match (map-get? authorised-minters { minter: tx-sender })
      rec (map-set authorised-minters
            { minter: tx-sender }
            (merge rec { mints-issued: (+ (get mints-issued rec) u1) })
          )
      false
    )

    ;; Advance the global counter
    (var-set last-token-id next-id)

    (ok next-id)
  )
)

;; ===========================
;; Certificate Management
;; ===========================

;; Revoke a batch certificate (e.g. product recall or fraud detection).
;; Only the contract owner or an active minter may revoke.
(define-public (revoke-certificate (token-id uint))
  (begin
    (asserts! (token-exists token-id) ERR-TOKEN-NOT-FOUND)
    (asserts! (or (is-contract-owner) (is-authorised-minter tx-sender)) ERR-NOT-AUTHORIZED)
    (match (map-get? batch-certificate { token-id: token-id })
      cert (ok (map-set batch-certificate
                  { token-id: token-id }
                  (merge cert { is-revoked: true })
                ))
      ERR-TOKEN-NOT-FOUND
    )
  )
)

;; Update the IPFS hash for a non-revoked certificate (e.g. updated off-chain metadata).
;; Only contract owner or active minters may do this.
(define-public (update-ipfs-hash (token-id uint) (new-ipfs-hash (string-ascii 128)))
  (begin
    (asserts! (token-exists token-id) ERR-TOKEN-NOT-FOUND)
    (asserts! (or (is-contract-owner) (is-authorised-minter tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (> (len new-ipfs-hash) u0) ERR-INVALID-PARAMS)
    (match (map-get? batch-certificate { token-id: token-id })
      cert (begin
              (asserts! (not (get is-revoked cert)) ERR-BATCH-REVOKED)
              (ok (map-set batch-certificate
                    { token-id: token-id }
                    (merge cert { ipfs-hash: new-ipfs-hash })
                  ))
            )
      ERR-TOKEN-NOT-FOUND
    )
  )
)

;; ===========================
;; Age-Verification Compliance
;; ===========================

;; Record an age-verification compliance event against a batch NFT.
;; Only registered, active verifiers may submit records.
;; Subsequent calls by the same verifier update the existing record.
(define-public (record-age-verification
    (token-id     uint)
    (jurisdiction (string-ascii 64))
    (method       (string-ascii 64))
    (compliant    bool)
    (notes        (string-ascii 256))
  )
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-authorised-verifier tx-sender) ERR-VERIFIER-NOT-FOUND)
    (asserts! (token-exists token-id) ERR-TOKEN-NOT-FOUND)
    (asserts! (> (len jurisdiction) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len method) u0) ERR-INVALID-PARAMS)
    ;; Batch must not be revoked
    (match (map-get? batch-certificate { token-id: token-id })
      cert (asserts! (not (get is-revoked cert)) ERR-BATCH-REVOKED)
      (asserts! false ERR-TOKEN-NOT-FOUND)
    )
    (ok (map-set age-verification-records
          { token-id: token-id, verifier: tx-sender }
          {
            verified-at-block: stacks-block-height,
            jurisdiction:      jurisdiction,
            method:            method,
            compliant:         compliant,
            notes:             notes
          }
        ))
  )
)

;; ===========================
;; SIP-009 NFT Interface
;; ===========================

(define-public (transfer (token-id uint) (sender principal) (recipient principal))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (token-exists token-id) ERR-TOKEN-NOT-FOUND)
    ;; SIP-009: tx-sender must equal sender
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHORIZED)
    ;; sender must own the token or hold a valid approval
    (asserts!
      (or
        (is-token-owner token-id sender)
        (check-single-approval token-id sender)
        (check-operator-approved token-id sender)
      )
      ERR-NOT-OWNER
    )
    ;; Clear single-token approval on transfer
    (map-delete token-approvals { token-id: token-id })
    (map-set token-owner { token-id: token-id } { owner: recipient })
    (ok true)
  )
)

(define-read-only (get-last-token-id)
  (ok (var-get last-token-id))
)

(define-read-only (get-token-uri (token-id uint))
  (if (token-exists token-id)
    (ok (some (var-get base-uri)))
    (ok none)
  )
)

(define-read-only (get-owner (token-id uint))
  (if (token-exists token-id)
    (ok (some (get owner (unwrap-panic (map-get? token-owner { token-id: token-id })))))
    (ok none)
  )
)

;; ===========================
;; Approval Functions
;; ===========================

;; Approve a single principal to transfer a specific token on your behalf
(define-public (approve (token-id uint) (approved principal))
  (begin
    (asserts! (is-token-owner token-id tx-sender) ERR-NOT-OWNER)
    (ok (map-set token-approvals { token-id: token-id } { approved: approved }))
  )
)

;; Clear a single-token approval
(define-public (revoke-approval (token-id uint))
  (begin
    (asserts! (is-token-owner token-id tx-sender) ERR-NOT-OWNER)
    (ok (map-delete token-approvals { token-id: token-id }))
  )
)

;; Grant or revoke operator access over ALL tokens owned by tx-sender
(define-public (set-operator-approval (operator principal) (approved bool))
  (ok (map-set operator-approvals
        { owner: tx-sender, operator: operator }
        { approved: approved }
      ))
)

;; ===========================
;; Read-Only Queries
;; ===========================

;; Retrieve full batch certificate metadata for a token
(define-read-only (get-batch-certificate (token-id uint))
  (map-get? batch-certificate { token-id: token-id })
)

;; Resolve a human-readable batch-id to its token-id
(define-read-only (get-token-by-batch-id (batch-id (string-ascii 64)))
  (map-get? batch-id-to-token { batch-id: batch-id })
)

;; Retrieve an age-verification record for a given (token, verifier) pair
(define-read-only (get-age-verification (token-id uint) (verifier principal))
  (map-get? age-verification-records { token-id: token-id, verifier: verifier })
)

;; Retrieve minter registration info
(define-read-only (get-minter-info (minter principal))
  (map-get? authorised-minters { minter: minter })
)

;; Retrieve verifier registration info
(define-read-only (get-verifier-info (verifier principal))
  (map-get? authorised-verifiers { verifier: verifier })
)

;; Returns true when the token exists and has NOT been revoked
(define-read-only (is-certificate-valid (token-id uint))
  (match (map-get? batch-certificate { token-id: token-id })
    cert (ok (not (get is-revoked cert)))
    (err u104)
  )
)

;; Returns the ABV in basis points (e.g. 4000 => 40.00% ABV)
(define-read-only (get-abv-basis-points (token-id uint))
  (match (map-get? batch-certificate { token-id: token-id })
    cert (ok (get abv-basis-points cert))
    (err u104)
  )
)

;; High-level contract summary
(define-read-only (get-contract-info)
  (ok {
    owner:        CONTRACT-OWNER,
    total-supply: (var-get last-token-id),
    max-supply:   MAX-SUPPLY,
    is-paused:    (var-get contract-paused),
    base-uri:     (var-get base-uri)
  })
)
