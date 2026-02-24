# SpiritCert

NFT-based authentication and age-verification compliance for alcoholic beverage batches on the Stacks blockchain.

SpiritCert mints SIP-009 NFTs that anchor batch-level authentication data — distillery, ABV, provenance, and an IPFS-hosted certificate — directly on-chain. Authorised verifiers can attach age-verification compliance records to each NFT, creating an immutable, auditable trail from production to point-of-sale.

---

## Features

- **Batch Certificate NFTs** — Each minted token represents a unique alcoholic beverage batch with on-chain metadata (distillery, product name, spirit type, country of origin, vintage, bottling year, ABV, batch size, IPFS hash).
- **SIP-009 Compliance** — Implements the standard Stacks NFT trait: `get-last-token-id`, `get-token-uri`, `get-owner`, and `transfer`.
- **Permissioned Minting** — Only principals registered by the contract owner as active minters (e.g. distilleries, certifying bodies) may mint batch certificates.
- **Age-Verification Compliance Records** — Licensed retailers and regulators registered as verifiers can attach jurisdiction-specific compliance events to any active batch NFT.
- **Certificate Revocation** — The contract owner or any active minter can revoke a certificate (e.g. product recall, fraud detection). Revoked tokens cannot receive new verification records or IPFS updates.
- **IPFS Hash Updates** — Minters and the contract owner can update the off-chain metadata pointer for non-revoked certificates.
- **Token Approvals** — Supports single-token approvals and full operator approvals for delegated transfers.
- **Contract Pause** — The owner can pause minting, transfers, and verification record submission.
- **Supply Cap** — Hard-coded maximum supply of 1,000,000 tokens.

---

## Contract Functions

### Admin

#### `set-contract-paused`
```
(set-contract-paused (paused bool))
```
Pauses or unpauses minting, transfers, and age-verification submissions. Restricted to the contract owner.

---

#### `set-base-uri`
```
(set-base-uri (new-uri (string-ascii 128)))
```
Updates the base URI used for token metadata resolution. Restricted to the contract owner.

---

#### `register-minter`
```
(register-minter (minter principal) (name (string-ascii 128)))
```
Registers a principal as an authorised minter with the given display name. Restricted to the contract owner.

---

#### `deactivate-minter`
```
(deactivate-minter (minter principal))
```
Deactivates a registered minter, preventing future minting. Restricted to the contract owner.

---

#### `register-verifier`
```
(register-verifier (verifier principal) (name (string-ascii 128)))
```
Registers a principal as an authorised age-verification verifier. Restricted to the contract owner.

---

#### `deactivate-verifier`
```
(deactivate-verifier (verifier principal))
```
Deactivates a registered verifier. Restricted to the contract owner.

---

### Minting

#### `mint-batch-certificate`
```
(mint-batch-certificate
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
  (ipfs-hash         (string-ascii 128)))
```
Mints a new batch certificate NFT to `recipient`. The caller must be a registered, active minter. `batch-id` must be globally unique. ABV is expressed in basis points (e.g. `4000` = 40.00%); valid range is `10`–`10000`. Returns the newly assigned `token-id`.

---

### Certificate Management

#### `revoke-certificate`
```
(revoke-certificate (token-id uint))
```
Marks a batch certificate as revoked. Callable by the contract owner or any active minter. Revoked certificates cannot be updated or receive new verification records.

---

#### `update-ipfs-hash`
```
(update-ipfs-hash (token-id uint) (new-ipfs-hash (string-ascii 128)))
```
Updates the IPFS content identifier for a non-revoked certificate. Callable by the contract owner or any active minter.

---

### Age-Verification Compliance

#### `record-age-verification`
```
(record-age-verification
  (token-id     uint)
  (jurisdiction (string-ascii 64))
  (method       (string-ascii 64))
  (compliant    bool)
  (notes        (string-ascii 256)))
```
Submits an age-verification compliance record against a batch NFT. Only registered, active verifiers may call this function. The token must exist and must not be revoked. A verifier may submit multiple times; each subsequent call overwrites the previous record for that `(token-id, verifier)` pair. `jurisdiction` should be an ISO 3166-1 alpha-2 country code or regional equivalent. `method` describes the verification approach (e.g. `"ID-scan"`, `"KYC-provider"`, `"manual"`).

---

### SIP-009 NFT Interface

#### `transfer`
```
(transfer (token-id uint) (sender principal) (recipient principal))
```
Transfers a token from `sender` to `recipient`. `tx-sender` must equal `sender`. The sender must own the token, hold a single-token approval, or be an approved operator. Clears any existing single-token approval on completion.

---

#### `get-last-token-id`
```
(get-last-token-id)
```
Returns the highest token ID minted so far.

---

#### `get-token-uri`
```
(get-token-uri (token-id uint))
```
Returns the base metadata URI if the token exists, otherwise `none`.

---

#### `get-owner`
```
(get-owner (token-id uint))
```
Returns the current owner principal of a token, or `none` if the token does not exist.

---

### Approval Functions

#### `approve`
```
(approve (token-id uint) (approved principal))
```
Grants a specific principal the right to transfer a single token on the caller's behalf. The caller must own the token.

---

#### `revoke-approval`
```
(revoke-approval (token-id uint))
```
Clears the single-token approval for a token the caller owns.

---

#### `set-operator-approval`
```
(set-operator-approval (operator principal) (approved bool))
```
Grants or revokes an operator's ability to transfer all tokens owned by the caller.

---

### Read-Only Queries

#### `get-batch-certificate`
```
(get-batch-certificate (token-id uint))
```
Returns the full batch certificate struct for a token, or `none`.

---

#### `get-token-by-batch-id`
```
(get-token-by-batch-id (batch-id (string-ascii 64)))
```
Resolves a human-readable batch identifier to its `token-id`.

---

#### `get-age-verification`
```
(get-age-verification (token-id uint) (verifier principal))
```
Returns the age-verification record submitted by a specific verifier for a given token.

---

#### `get-minter-info`
```
(get-minter-info (minter principal))
```
Returns registration details for a minter principal: name, active status, and total mints issued.

---

#### `get-verifier-info`
```
(get-verifier-info (verifier principal))
```
Returns registration details for a verifier principal: name and active status.

---

#### `is-certificate-valid`
```
(is-certificate-valid (token-id uint))
```
Returns `(ok true)` if the token exists and has not been revoked; `(ok false)` if it is revoked; `(err u104)` if the token does not exist.

---

#### `get-abv-basis-points`
```
(get-abv-basis-points (token-id uint))
```
Returns the ABV stored as basis points for a given token (e.g. `4000` represents 40.00% ABV).

---

#### `get-contract-info`
```
(get-contract-info)
```
Returns a summary of the contract state: owner principal, current total supply, max supply, pause status, and base URI.

---

## ABV Basis Points Reference

| Basis Points | ABV     |
|-------------|---------|
| 10          | 0.10%   |
| 500         | 5.00%   |
| 1200        | 12.00%  |
| 4000        | 40.00%  |
| 6300        | 63.00%  |
| 10000       | 100.00% |

---

## Error Codes

| Code | Constant                | Meaning                                          |
|------|-------------------------|--------------------------------------------------|
| u100 | ERR-NOT-AUTHORIZED      | Caller lacks permission                          |
| u101 | ERR-NOT-FOUND           | Requested record not found                       |
| u102 | ERR-ALREADY-EXISTS      | Batch ID already registered                      |
| u103 | ERR-INVALID-PARAMS      | One or more parameters failed validation         |
| u104 | ERR-TOKEN-NOT-FOUND     | Token ID does not exist                          |
| u105 | ERR-NOT-OWNER           | Caller does not own the token                    |
| u106 | ERR-BATCH-REVOKED       | Certificate has been revoked                     |
| u107 | ERR-ALREADY-VERIFIED    | Reserved                                         |
| u108 | ERR-VERIFIER-NOT-FOUND  | Caller is not a registered active verifier       |
| u109 | ERR-MINT-LIMIT-REACHED  | Maximum supply of 1,000,000 tokens reached       |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- [Node.js](https://nodejs.org/) 18+ (optional, for off-chain tooling)
- [Stacks CLI](https://github.com/blockstack/stacks.js) (optional, for deployment scripting)

### Setup

1. Clone the repository:

```
git clone https://github.com/your-org/spiritcert.git
cd spiritcert
```

2. Install Clarinet if not already installed:

```
brew install clarinet
```

Or via the official installer on Linux:

```
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

3. Verify the installation:

```
clarinet --version
```

4. Check the project configuration:

```
clarinet check
```

This validates the Clarity source files and `Clarinet.toml` configuration.

---

## Running Tests

Run the test suite against a local simulated chain:

```
clarinet test
```

To run a specific test file:

```
clarinet test tests/spiritcert_test.ts
```

---

## Local Development Console

Launch an interactive REPL with the contract pre-deployed on a simulated chain:

```
clarinet console
```

Example: mint a certificate in the console

```clarity
;; Register a minter (called as deployer)
(contract-call? .spiritcert register-minter 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM "Glenfiddich Distillery")

;; Mint a batch certificate
(contract-call? .spiritcert mint-batch-certificate
  'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM
  "GF-2024-001"
  "Glenfiddich Distillery"
  "Glenfiddich 12 Year"
  "whisky"
  "GB"
  u2012
  u2024
  u4000
  u5000
  "QmYwAPJzv5CZsnA625s3Xf2nemtYgPpHdWEz79ojWnPbdG"
)
```

---

## Deployment

### Testnet

1. Configure your deployer wallet in `settings/Testnet.toml`.

2. Deploy to the Stacks testnet:

```
clarinet deployments apply --testnet
```

3. After deployment, register at least one minter and one verifier before minting:

```clarity
(contract-call? .spiritcert register-minter 'YOUR_MINTER_PRINCIPAL "Minter Name")
(contract-call? .spiritcert register-verifier 'YOUR_VERIFIER_PRINCIPAL "Verifier Name")
```

### Mainnet

1. Configure your deployer wallet in `settings/Mainnet.toml`. Never commit private keys or mnemonics to version control.

2. Run a final check:

```
clarinet check
clarinet test
```

3. Deploy:

```
clarinet deployments apply --mainnet
```

4. Verify the deployment by calling `get-contract-info` on-chain and confirming the returned owner matches your deployer address.

---

## Security Considerations

- The `CONTRACT-OWNER` is set to `tx-sender` at deployment time and cannot be changed. Use a secure, hardware-backed wallet for mainnet deployment.
- Minter and verifier deactivation is non-destructive; historical records remain on-chain.
- ABV values are validated against `MIN-ABV-BP` (10) and `MAX-ABV-BP` (10000) at mint time.
- The contract pause mechanism covers minting, transfers, and age-verification submissions but does not prevent read-only queries or admin registration actions.
- Revoked certificates are permanent; there is no unrevoke function by design.

---

## License

MIT