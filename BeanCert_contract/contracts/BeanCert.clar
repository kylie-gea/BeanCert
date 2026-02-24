;; BeanCert
;; Tokenizes coffee bean batches with oracle-fed fair trade and origin attestations,
;; delivering verifiable sourcing guarantees on-chain.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-ORACLE            (err u101))
(define-constant ERR-BATCH-NOT-FOUND       (err u102))
(define-constant ERR-BATCH-ALREADY-EXISTS  (err u103))
(define-constant ERR-NOT-AUTHORIZED        (err u104))
(define-constant ERR-INVALID-PARAM         (err u105))
(define-constant ERR-ORACLE-ALREADY-REG    (err u106))
(define-constant ERR-ORACLE-NOT-FOUND      (err u107))
(define-constant ERR-BATCH-REVOKED         (err u108))
(define-constant ERR-TOKEN-NOT-FOUND       (err u109))
(define-constant ERR-NOT-TOKEN-OWNER       (err u110))

;; Attestation type codes
(define-constant ATTEST-FAIR-TRADE  u1)
(define-constant ATTEST-ORIGIN      u2)
(define-constant ATTEST-ORGANIC     u3)
(define-constant ATTEST-ALTITUDE    u4)
(define-constant ATTEST-PROCESS     u5)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var last-batch-id uint u0)
(define-data-var last-token-id uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Registered oracles allowed to submit attestations
(define-map oracles
  { oracle: principal }
  {
    name:          (string-ascii 64),
    active:        bool,
    registered-at: uint
  }
)

;; Coffee bean batch records
(define-map batches
  { batch-id: uint }
  {
    producer:      principal,
    farm-name:     (string-ascii 64),
    country:       (string-ascii 32),
    region:        (string-ascii 64),
    variety:       (string-ascii 64),
    harvest-year:  uint,
    weight-kg:     uint,
    created-at:    uint,
    revoked:       bool,
    revoke-reason: (string-ascii 128)
  }
)

;; Attestations issued by oracles for a batch.
;; Keyed by (batch-id, attest-type, oracle) so multiple oracles may attest
;; the same property independently.
(define-map attestations
  { batch-id: uint, attest-type: uint, oracle: principal }
  {
    value:      (string-ascii 256),  ;; human-readable value / detail
    score:      uint,                ;; optional numeric score 0-100; 0 means n/a
    issued-at:  uint,
    expires-at: uint,                ;; 0 means never expires
    valid:      bool
  }
)

;; SFT-style ownership tokens representing fractional batch shares (in kg).
(define-map tokens
  { token-id: uint }
  {
    batch-id:  uint,
    owner:     principal,
    amount-kg: uint,
    minted-at: uint
  }
)

;; Running total of kg already tokenized for each batch
(define-map batch-tokenized-kg
  { batch-id: uint }
  { total-kg: uint }
)

;; Per-owner, per-batch kg balance index
(define-map owner-batch-balance
  { owner: principal, batch-id: uint }
  { amount-kg: uint }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-registered-oracle (who principal))
  (match (map-get? oracles { oracle: who })
    entry (get active entry)
    false
  )
)

(define-private (batch-exists (batch-id uint))
  (is-some (map-get? batches { batch-id: batch-id }))
)

(define-private (get-tokenized-kg (batch-id uint))
  (default-to u0
    (get total-kg (map-get? batch-tokenized-kg { batch-id: batch-id }))
  )
)

(define-private (get-owner-balance (who principal) (batch-id uint))
  (default-to u0
    (get amount-kg (map-get? owner-batch-balance { owner: who, batch-id: batch-id }))
  )
)

;; ============================================================
;; Oracle Management  (contract owner only)
;; ============================================================

(define-public (register-oracle (oracle principal) (name (string-ascii 64)))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? oracles { oracle: oracle })) ERR-ORACLE-ALREADY-REG)
    (asserts! (> (len name) u0) ERR-INVALID-PARAM)
    (map-set oracles
      { oracle: oracle }
      {
        name:          name,
        active:        true,
        registered-at: stacks-block-height
      }
    )
    (ok oracle)
  )
)

(define-public (deactivate-oracle (oracle principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? oracles { oracle: oracle })
      entry
        (begin
          (map-set oracles { oracle: oracle }
            (merge entry { active: false }))
          (ok oracle)
        )
      ERR-ORACLE-NOT-FOUND
    )
  )
)

(define-public (reactivate-oracle (oracle principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? oracles { oracle: oracle })
      entry
        (begin
          (map-set oracles { oracle: oracle }
            (merge entry { active: true }))
          (ok oracle)
        )
      ERR-ORACLE-NOT-FOUND
    )
  )
)

;; ============================================================
;; Batch Registration  (any producer)
;; ============================================================

(define-public (register-batch
    (farm-name    (string-ascii 64))
    (country      (string-ascii 32))
    (region       (string-ascii 64))
    (variety      (string-ascii 64))
    (harvest-year uint)
    (weight-kg    uint)
  )
  (let
    (
      (new-id (+ (var-get last-batch-id) u1))
    )
    (asserts! (> (len farm-name) u0) ERR-INVALID-PARAM)
    (asserts! (> (len country)   u0) ERR-INVALID-PARAM)
    (asserts! (> weight-kg       u0) ERR-INVALID-PARAM)
    (asserts! (> harvest-year    u0) ERR-INVALID-PARAM)
    (map-set batches
      { batch-id: new-id }
      {
        producer:      tx-sender,
        farm-name:     farm-name,
        country:       country,
        region:        region,
        variety:       variety,
        harvest-year:  harvest-year,
        weight-kg:     weight-kg,
        created-at:    stacks-block-height,
        revoked:       false,
        revoke-reason: ""
      }
    )
    (var-set last-batch-id new-id)
    (ok new-id)
  )
)

;; Revoke a batch - callable by contract owner OR the original producer
(define-public (revoke-batch (batch-id uint) (reason (string-ascii 128)))
  (match (map-get? batches { batch-id: batch-id })
    entry
      (begin
        (asserts!
          (or (is-owner) (is-eq tx-sender (get producer entry)))
          ERR-NOT-AUTHORIZED
        )
        (asserts! (not (get revoked entry)) ERR-BATCH-REVOKED)
        (map-set batches { batch-id: batch-id }
          (merge entry { revoked: true, revoke-reason: reason }))
        (ok batch-id)
      )
    ERR-BATCH-NOT-FOUND
  )
)

;; ============================================================
;; Attestation Submission  (registered oracles only)
;; ============================================================

(define-public (submit-attestation
    (batch-id    uint)
    (attest-type uint)
    (value       (string-ascii 256))
    (score       uint)
    (expires-at  uint)
  )
  (begin
    (asserts! (is-registered-oracle tx-sender) ERR-NOT-ORACLE)
    (asserts! (batch-exists batch-id) ERR-BATCH-NOT-FOUND)
    (asserts!
      (match (map-get? batches { batch-id: batch-id })
        entry (not (get revoked entry))
        false
      )
      ERR-BATCH-REVOKED
    )
    (asserts! (and (>= attest-type u1) (<= attest-type u5)) ERR-INVALID-PARAM)
    (asserts! (<= score u100) ERR-INVALID-PARAM)
    (asserts! (> (len value) u0) ERR-INVALID-PARAM)
    (map-set attestations
      { batch-id: batch-id, attest-type: attest-type, oracle: tx-sender }
      {
        value:      value,
        score:      score,
        issued-at:  stacks-block-height,
        expires-at: expires-at,
        valid:      true
      }
    )
    (ok true)
  )
)

;; Invalidate a previously submitted attestation.
;; Callable by the issuing oracle or the contract owner.
(define-public (invalidate-attestation
    (batch-id    uint)
    (attest-type uint)
    (oracle      principal)
  )
  (begin
    (asserts!
      (or (is-owner) (is-eq tx-sender oracle))
      ERR-NOT-AUTHORIZED
    )
    (match (map-get? attestations { batch-id: batch-id, attest-type: attest-type, oracle: oracle })
      entry
        (begin
          (map-set attestations
            { batch-id: batch-id, attest-type: attest-type, oracle: oracle }
            (merge entry { valid: false }))
          (ok true)
        )
      ERR-BATCH-NOT-FOUND
    )
  )
)

;; ============================================================
;; Token Minting - fractional batch shares
;; ============================================================

;; Mint a token representing `amount-kg` kg of a batch.
;; Only the batch producer may mint tokens for their batch.
(define-public (mint-token (batch-id uint) (amount-kg uint))
  (match (map-get? batches { batch-id: batch-id })
    entry
      (let
        (
          (already-tokenized (get-tokenized-kg batch-id))
          (available-kg      (- (get weight-kg entry) already-tokenized))
          (new-token-id      (+ (var-get last-token-id) u1))
        )
        (asserts! (is-eq tx-sender (get producer entry)) ERR-NOT-AUTHORIZED)
        (asserts! (not (get revoked entry)) ERR-BATCH-REVOKED)
        (asserts! (> amount-kg u0) ERR-INVALID-PARAM)
        (asserts! (<= amount-kg available-kg) ERR-INVALID-PARAM)
        (map-set tokens
          { token-id: new-token-id }
          {
            batch-id:  batch-id,
            owner:     tx-sender,
            amount-kg: amount-kg,
            minted-at: stacks-block-height
          }
        )
        (map-set batch-tokenized-kg
          { batch-id: batch-id }
          { total-kg: (+ already-tokenized amount-kg) }
        )
        (map-set owner-batch-balance
          { owner: tx-sender, batch-id: batch-id }
          { amount-kg: (+ (get-owner-balance tx-sender batch-id) amount-kg) }
        )
        (var-set last-token-id new-token-id)
        (ok new-token-id)
      )
    ERR-BATCH-NOT-FOUND
  )
)

;; Transfer a token to a new owner
(define-public (transfer-token (token-id uint) (recipient principal))
  (match (map-get? tokens { token-id: token-id })
    token
      (let
        (
          (current-owner (get owner token))
          (batch-id      (get batch-id token))
          (amount-kg     (get amount-kg token))
        )
        (asserts! (is-eq tx-sender current-owner) ERR-NOT-TOKEN-OWNER)
        (asserts! (not (is-eq recipient current-owner)) ERR-INVALID-PARAM)
        (map-set tokens { token-id: token-id }
          (merge token { owner: recipient }))
        (map-set owner-batch-balance
          { owner: current-owner, batch-id: batch-id }
          { amount-kg: (- (get-owner-balance current-owner batch-id) amount-kg) }
        )
        (map-set owner-batch-balance
          { owner: recipient, batch-id: batch-id }
          { amount-kg: (+ (get-owner-balance recipient batch-id) amount-kg) }
        )
        (ok true)
      )
    ERR-TOKEN-NOT-FOUND
  )
)

;; ============================================================
;; Read-Only Queries
;; ============================================================

(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id })
)

(define-read-only (get-attestation (batch-id uint) (attest-type uint) (oracle principal))
  (map-get? attestations { batch-id: batch-id, attest-type: attest-type, oracle: oracle })
)

(define-read-only (get-token (token-id uint))
  (map-get? tokens { token-id: token-id })
)

(define-read-only (get-oracle-info (oracle principal))
  (map-get? oracles { oracle: oracle })
)

(define-read-only (get-last-batch-id)
  (var-get last-batch-id)
)

(define-read-only (get-last-token-id)
  (var-get last-token-id)
)

(define-read-only (get-batch-tokenized-kg (batch-id uint))
  (get-tokenized-kg batch-id)
)

(define-read-only (get-owner-token-balance (owner principal) (batch-id uint))
  (get-owner-balance owner batch-id)
)

;; Returns true when the attestation exists, has not been invalidated,
;; and has not passed its expiry block (or never expires when expires-at is 0).
(define-read-only (is-attestation-valid (batch-id uint) (attest-type uint) (oracle principal))
  (match (map-get? attestations { batch-id: batch-id, attest-type: attest-type, oracle: oracle })
    entry
      (and
        (get valid entry)
        (or
          (is-eq (get expires-at entry) u0)
          (>= (get expires-at entry) stacks-block-height)
        )
      )
    false
  )
)

;; Returns the kg still available for tokenization in a batch
(define-read-only (get-available-kg (batch-id uint))
  (match (map-get? batches { batch-id: batch-id })
    entry (some (- (get weight-kg entry) (get-tokenized-kg batch-id)))
    none
  )
)

;; ============================================================
;; Contract Metadata
;; ============================================================

(define-read-only (get-contract-info)
  {
    name:    "BeanCert",
    version: "1.0.0",
    owner:   CONTRACT-OWNER
  }
)
