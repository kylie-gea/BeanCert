# BeanCert

Tokenizes coffee bean batches with oracle-fed fair trade and origin attestations, delivering verifiable sourcing guarantees on-chain. Built as a Clarity smart contract on the Stacks blockchain.

---

## Features

- **Batch Registration** — Producers register coffee bean batches with farm, origin, variety, harvest year, and weight metadata.
- **Oracle Attestations** — Authorized oracles submit verifiable fair trade, origin, organic, altitude, and processing attestations per batch.
- **Attestation Lifecycle** — Attestations support optional expiry blocks and can be invalidated by the issuing oracle or contract owner.
- **Fractional Tokenization** — Producers mint semi-fungible tokens representing kilogram shares of a batch, enabling fractional ownership and trade.
- **Token Transfers** — Token holders transfer batch share tokens to any recipient.
- **Batch Revocation** — Producers or the contract owner can revoke a batch with a stated reason, blocking further attestations and minting.
- **Oracle Management** — The contract owner registers, deactivates, and reactivates oracles independently.
- **On-chain Validity Checks** — Read-only queries verify whether a given attestation is currently valid, considering both the validity flag and expiry block.

---

## Attestation Types

| Code | Constant          | Description                        |
|------|-------------------|------------------------------------|
| `1`  | `ATTEST-FAIR-TRADE` | Fair trade certification status   |
| `2`  | `ATTEST-ORIGIN`     | Geographic origin verification    |
| `3`  | `ATTEST-ORGANIC`    | Organic certification status      |
| `4`  | `ATTEST-ALTITUDE`   | Growing altitude attestation      |
| `5`  | `ATTEST-PROCESS`    | Processing method attestation     |

---

## Contract Functions

### Oracle Management

#### `register-oracle`
**Access:** Contract owner only

| Parameter | Type | Description |
|-----------|------|-------------|
| `oracle` | `principal` | Address of the oracle to register |
| `name` | `string-ascii 64` | Human-readable name for the oracle |

Registers a new oracle, marking it active and recording the current block height. Returns the oracle principal on success.

---

#### `deactivate-oracle`
**Access:** Contract owner only

| Parameter | Type | Description |
|-----------|------|-------------|
| `oracle` | `principal` | Address of the oracle to deactivate |

Sets the oracle's `active` flag to `false`, preventing it from submitting new attestations. Returns the oracle principal on success.

---

#### `reactivate-oracle`
**Access:** Contract owner only

| Parameter | Type | Description |
|-----------|------|-------------|
| `oracle` | `principal` | Address of the oracle to reactivate |

Restores the oracle's `active` flag to `true`. Returns the oracle principal on success.

---

### Batch Registration

#### `register-batch`
**Access:** Any principal (acts as the batch producer)

| Parameter | Type | Description |
|-----------|------|-------------|
| `farm-name` | `string-ascii 64` | Name of the farm |
| `country` | `string-ascii 32` | Country of origin |
| `region` | `string-ascii 64` | Region within the country |
| `variety` | `string-ascii 64` | Coffee variety or cultivar |
| `harvest-year` | `uint` | Year of harvest |
| `weight-kg` | `uint` | Total batch weight in kilograms |

Creates a new batch record with an auto-incremented batch ID. Returns the new batch ID on success.

---

#### `revoke-batch`
**Access:** Contract owner or the batch producer

| Parameter | Type | Description |
|-----------|------|-------------|
| `batch-id` | `uint` | ID of the batch to revoke |
| `reason` | `string-ascii 128` | Human-readable revocation reason |

Marks a batch as revoked, blocking further attestation submissions and token minting. Returns the batch ID on success.

---

### Attestation Submission

#### `submit-attestation`
**Access:** Registered active oracles only

| Parameter | Type | Description |
|-----------|------|-------------|
| `batch-id` | `uint` | Target batch ID |
| `attest-type` | `uint` | Attestation type code (1–5) |
| `value` | `string-ascii 256` | Human-readable attestation detail |
| `score` | `uint` | Optional numeric score (0–100; use `0` for not applicable) |
| `expires-at` | `uint` | Block height at which attestation expires; use `0` for no expiry |

Records an attestation keyed by `(batch-id, attest-type, oracle)`. Multiple oracles may independently attest the same property for the same batch. Returns `true` on success.

---

#### `invalidate-attestation`
**Access:** Issuing oracle or contract owner

| Parameter | Type | Description |
|-----------|------|-------------|
| `batch-id` | `uint` | Target batch ID |
| `attest-type` | `uint` | Attestation type code |
| `oracle` | `principal` | Oracle address that issued the attestation |

Sets the attestation's `valid` flag to `false`. Returns `true` on success.

---

### Token Minting and Transfer

#### `mint-token`
**Access:** Batch producer only

| Parameter | Type | Description |
|-----------|------|-------------|
| `batch-id` | `uint` | Batch to tokenize |
| `amount-kg` | `uint` | Kilograms to represent in this token |

Mints a new token representing a fractional kilogram share of the batch. The total minted kilograms across all tokens cannot exceed the batch's registered weight. Updates the batch's tokenized total and the producer's balance index. Returns the new token ID on success.

---

#### `transfer-token`
**Access:** Current token owner only

| Parameter | Type | Description |
|-----------|------|-------------|
| `token-id` | `uint` | ID of the token to transfer |
| `recipient` | `principal` | Address of the new owner |

Transfers ownership of a token to a recipient. Updates both the sender's and recipient's `owner-batch-balance` index. Returns `true` on success.

---

### Read-Only Queries

#### `get-batch`
Returns the full batch record for a given `batch-id`, or `none` if not found.

#### `get-attestation`
Returns the attestation record for a given `(batch-id, attest-type, oracle)` triple, or `none` if not found.

#### `get-token`
Returns the token record for a given `token-id`, or `none` if not found.

#### `get-oracle-info`
Returns the oracle record for a given `oracle` principal, or `none` if not found.

#### `get-last-batch-id`
Returns the most recently assigned batch ID.

#### `get-last-token-id`
Returns the most recently assigned token ID.

#### `get-batch-tokenized-kg`
Returns the total kilograms already tokenized for a given `batch-id`.

#### `get-owner-token-balance`
Returns the total kilogram balance held by an `owner` for a specific `batch-id`.

#### `is-attestation-valid`
Returns `true` if the attestation for `(batch-id, attest-type, oracle)` exists, has not been invalidated, and has not passed its expiry block. Returns `false` otherwise.

#### `get-available-kg`
Returns `(some uint)` representing kilograms still available for tokenization in a batch, or `none` if the batch does not exist.

#### `get-contract-info`
Returns a map containing the contract name (`"BeanCert"`), version (`"1.0.0"`), and the contract owner principal.

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| `u100` | `ERR-NOT-OWNER` | Caller is not the contract owner |
| `u101` | `ERR-NOT-ORACLE` | Caller is not a registered active oracle |
| `u102` | `ERR-BATCH-NOT-FOUND` | Batch ID does not exist |
| `u103` | `ERR-BATCH-ALREADY-EXISTS` | Batch ID already registered |
| `u104` | `ERR-NOT-AUTHORIZED` | Caller lacks permission for this action |
| `u105` | `ERR-INVALID-PARAM` | One or more parameters failed validation |
| `u106` | `ERR-ORACLE-ALREADY-REG` | Oracle principal is already registered |
| `u107` | `ERR-ORACLE-NOT-FOUND` | Oracle principal is not registered |
| `u108` | `ERR-BATCH-REVOKED` | Batch has been revoked |
| `u109` | `ERR-TOKEN-NOT-FOUND` | Token ID does not exist |
| `u110` | `ERR-NOT-TOKEN-OWNER` | Caller does not own the token |

---

## Installation

### Prerequisites

- [Node.js](https://nodejs.org/) v18 or later
- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later

### Install Clarinet

```bash
brew install clarinet
```

Or using the installer script:

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

Verify the installation:

```bash
clarinet --version
```

### Clone and Set Up the Project

```bash
git clone <your-repo-url>
cd beancert
clarinet check
```

---

## Project Structure

```
beancert/
  contracts/
    beancert.clar        # Main contract
  tests/
    beancert_test.ts     # Clarinet tests
  Clarinet.toml          # Project configuration
  settings/
    Devnet.toml          # Local devnet configuration
    Testnet.toml         # Testnet configuration
    Mainnet.toml         # Mainnet configuration
```

---

## Running Tests

```bash
clarinet test
```

To run tests with verbose output:

```bash
clarinet test --reporter verbose
```

---

## Local Development

Start an interactive Clarinet console with the contract loaded:

```bash
clarinet console
```

Example session — register a batch and submit an attestation:

```clarity
;; Register a batch as the default deployer
(contract-call? .beancert register-batch "Finca El Paraiso" "Colombia" "Huila" "Gesha" u2023 u500)

;; Register an oracle (owner only)
(contract-call? .beancert register-oracle 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM "FairTrade Labs")

;; Submit an attestation as the oracle
(contract-call? .beancert submit-attestation u1 u1 "Certified Fair Trade – License #FT-2024-001" u95 u0)

;; Check attestation validity
(contract-call? .beancert is-attestation-valid u1 u1 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)
```

---

## Deployment

### Testnet

1. Add your testnet private key to `settings/Testnet.toml`.
2. Ensure your account is funded via the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).
3. Deploy:

```bash
clarinet deployments apply --testnet
```

### Mainnet

1. Add your mainnet private key to `settings/Mainnet.toml`.
2. Ensure the deploying address holds sufficient STX to cover transaction fees.
3. Deploy:

```bash
clarinet deployments apply --mainnet
```

After deployment, record the deployed contract address and update any off-chain services or oracle integrations accordingly.

---

## Security Notes

- The `CONTRACT-OWNER` is set to `tx-sender` at deployment time and cannot be changed after deployment. Use a secure, dedicated deployer address.
- Oracle principals should be tightly controlled. Deactivate compromised oracles immediately using `deactivate-oracle`.
- Batch revocation is permanent. A revoked batch cannot be un-revoked.
- Token minting is bounded by the registered `weight-kg` of the batch, preventing over-issuance.

---

## License

MIT