;; ZKP Employment Verification Contract
;; Allows employers to issue verifiable employment records and workers to prove employment without revealing sensitive data

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-parameters (err u104))
(define-constant err-employer-not-verified (err u105))
(define-constant err-record-already-terminated (err u106))
(define-constant err-invalid-proof (err u107))
(define-constant err-proof-expired (err u108))
(define-constant err-invalid-dates (err u109))
(define-constant err-cannot-modify (err u110))

;; Data Variables
(define-data-var next-employer-id uint u1)
(define-data-var next-record-id uint u1)
(define-data-var next-proof-id uint u1)
(define-data-var verification-validity-period uint u52560) ;; ~1 year in blocks

;; Data Maps

;; Employer Registry
(define-map employers
  { employer-id: uint }
  {
    owner: principal,
    company-name-hash: (buff 32),
    registration-block: uint,
    verified: bool,
    active: bool,
    issued-records: uint,
    reputation-score: uint
  }
)

(define-map employer-principals
  { employer: principal }
  { employer-id: uint }
)

;; Employment Records (commitment-based)
(define-map employment-records
  { record-id: uint }
  {
    employer-id: uint,
    worker-commitment: (buff 32),
    role-hash: (buff 32),
    department-hash: (buff 32),
    start-date: uint,
    end-date: (optional uint),
    created-block: uint,
    terminated: bool,
    termination-reason-hash: (optional (buff 32)),
    record-hash: (buff 32)
  }
)

(define-map worker-records
  { worker-commitment: (buff 32), employer-id: uint }
  { record-id: uint }
)

;; Verification Proofs
(define-map verification-proofs
  { proof-id: uint }
  {
    record-id: uint,
    proof-hash: (buff 32),
    claim-type: (string-ascii 50),
    generated-block: uint,
    expiry-block: uint,
    verified: bool,
    verifier: (optional principal)
  }
)

(define-map active-proofs
  { proof-hash: (buff 32) }
  { proof-id: uint }
)

;; Worker proof count tracking
(define-map worker-proof-count
  { worker-commitment: (buff 32) }
  { count: uint }
)

;; Verification requests
(define-map verification-requests
  { request-id: uint }
  {
    requester: principal,
    proof-hash: (buff 32),
    requested-block: uint,
    fulfilled: bool,
    result: (optional bool)
  }
)

(define-data-var next-request-id uint u1)

;; Private Functions

(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (increment-employer-id)
  (let ((current-id (var-get next-employer-id)))
    (var-set next-employer-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-record-id)
  (let ((current-id (var-get next-record-id)))
    (var-set next-record-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-proof-id)
  (let ((current-id (var-get next-proof-id)))
    (var-set next-proof-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-request-id)
  (let ((current-id (var-get next-request-id)))
    (var-set next-request-id (+ current-id u1))
    current-id
  )
)

(define-private (hash-concatenate (a (buff 32)) (b (buff 32)))
  (keccak256 (concat a b))
)

;; Public Functions

;; Employer Registration
(define-public (register-employer (company-name-hash (buff 32)))
  (let
    (
      (employer-id (increment-employer-id))
      (existing (map-get? employer-principals { employer: tx-sender }))
    )
    (asserts! (is-none existing) err-already-exists)
    (map-set employers
      { employer-id: employer-id }
      {
        owner: tx-sender,
        company-name-hash: company-name-hash,
        registration-block: stacks-block-height,
        verified: false,
        active: true,
        issued-records: u0,
        reputation-score: u100
      }
    )
    (map-set employer-principals
      { employer: tx-sender }
      { employer-id: employer-id }
    )
    (ok employer-id)
  )
)

;; Verify Employer (Owner only)
(define-public (verify-employer (employer-id uint))
  (let
    (
      (employer (unwrap! (map-get? employers { employer-id: employer-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (map-set employers
      { employer-id: employer-id }
      (merge employer { verified: true })
    )
    (ok true)
  )
)

;; Deactivate Employer (Owner only)
(define-public (deactivate-employer (employer-id uint))
  (let
    (
      (employer (unwrap! (map-get? employers { employer-id: employer-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (map-set employers
      { employer-id: employer-id }
      (merge employer { active: false })
    )
    (ok true)
  )
)

;; Issue Employment Record
(define-public (issue-employment-record
  (worker-commitment (buff 32))
  (role-hash (buff 32))
  (department-hash (buff 32))
  (start-date uint)
)
  (let
    (
      (employer-principal-data (unwrap! (map-get? employer-principals { employer: tx-sender }) err-unauthorized))
      (employer-id (get employer-id employer-principal-data))
      (employer (unwrap! (map-get? employers { employer-id: employer-id }) err-not-found))
      (record-id (increment-record-id))
      (existing-record (map-get? worker-records { worker-commitment: worker-commitment, employer-id: employer-id }))
      (record-hash (keccak256 (concat worker-commitment (concat role-hash department-hash))))
    )
    (asserts! (get verified employer) err-employer-not-verified)
    (asserts! (get active employer) err-unauthorized)
    (asserts! (is-none existing-record) err-already-exists)
    (asserts! (> start-date u0) err-invalid-parameters)
    
    (map-set employment-records
      { record-id: record-id }
      {
        employer-id: employer-id,
        worker-commitment: worker-commitment,
        role-hash: role-hash,
        department-hash: department-hash,
        start-date: start-date,
        end-date: none,
        created-block: stacks-block-height,
        terminated: false,
        termination-reason-hash: none,
        record-hash: record-hash
      }
    )
    
    (map-set worker-records
      { worker-commitment: worker-commitment, employer-id: employer-id }
      { record-id: record-id }
    )
    
    (map-set employers
      { employer-id: employer-id }
      (merge employer { issued-records: (+ (get issued-records employer) u1) })
    )
    
    (ok record-id)
  )
)

;; Terminate Employment Record
(define-public (terminate-employment-record
  (record-id uint)
  (end-date uint)
  (termination-reason-hash (buff 32))
)
  (let
    (
      (record (unwrap! (map-get? employment-records { record-id: record-id }) err-not-found))
      (employer-principal-data (unwrap! (map-get? employer-principals { employer: tx-sender }) err-unauthorized))
      (employer-id (get employer-id employer-principal-data))
    )
    (asserts! (is-eq (get employer-id record) employer-id) err-unauthorized)
    (asserts! (not (get terminated record)) err-record-already-terminated)
    (asserts! (>= end-date (get start-date record)) err-invalid-dates)
    
    (map-set employment-records
      { record-id: record-id }
      (merge record {
        terminated: true,
        end-date: (some end-date),
        termination-reason-hash: (some termination-reason-hash)
      })
    )
    
    (ok true)
  )
)

;; Generate Verification Proof
(define-public (generate-verification-proof
  (record-id uint)
  (proof-hash (buff 32))
  (claim-type (string-ascii 50))
)
  (let
    (
      (record (unwrap! (map-get? employment-records { record-id: record-id }) err-not-found))
      (proof-id (increment-proof-id))
      (expiry-block (+ stacks-block-height (var-get verification-validity-period)))
      (worker-count-data (default-to { count: u0 } (map-get? worker-proof-count { worker-commitment: (get worker-commitment record) })))
    )
    (asserts! (is-none (map-get? active-proofs { proof-hash: proof-hash })) err-already-exists)
    
    (map-set verification-proofs
      { proof-id: proof-id }
      {
        record-id: record-id,
        proof-hash: proof-hash,
        claim-type: claim-type,
        generated-block: stacks-block-height,
        expiry-block: expiry-block,
        verified: false,
        verifier: none
      }
    )
    
    (map-set active-proofs
      { proof-hash: proof-hash }
      { proof-id: proof-id }
    )
    
    (map-set worker-proof-count
      { worker-commitment: (get worker-commitment record) }
      { count: (+ (get count worker-count-data) u1) }
    )
    
    (ok proof-id)
  )
)

;; Verify Proof
(define-public (verify-proof (proof-hash (buff 32)))
  (let
    (
      (proof-lookup (unwrap! (map-get? active-proofs { proof-hash: proof-hash }) err-not-found))
      (proof-id (get proof-id proof-lookup))
      (proof (unwrap! (map-get? verification-proofs { proof-id: proof-id }) err-not-found))
      (record (unwrap! (map-get? employment-records { record-id: (get record-id proof) }) err-not-found))
    )
    (asserts! (<= stacks-block-height (get expiry-block proof)) err-proof-expired)
    
    (map-set verification-proofs
      { proof-id: proof-id }
      (merge proof {
        verified: true,
        verifier: (some tx-sender)
      })
    )
    
    (ok {
      valid: true,
      employer-id: (get employer-id record),
      claim-type: (get claim-type proof),
      generated-block: (get generated-block proof)
    })
  )
)

;; Request Verification
(define-public (request-verification (proof-hash (buff 32)))
  (let
    (
      (request-id (increment-request-id))
    )
    (map-set verification-requests
      { request-id: request-id }
      {
        requester: tx-sender,
        proof-hash: proof-hash,
        requested-block: stacks-block-height,
        fulfilled: false,
        result: none
      }
    )
    (ok request-id)
  )
)

;; Update Employer Reputation
(define-public (update-employer-reputation (employer-id uint) (new-score uint))
  (let
    (
      (employer (unwrap! (map-get? employers { employer-id: employer-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= new-score u1000) err-invalid-parameters)
    
    (map-set employers
      { employer-id: employer-id }
      (merge employer { reputation-score: new-score })
    )
    (ok true)
  )
)

;; Update Verification Validity Period
(define-public (update-verification-validity (new-period uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> new-period u0) err-invalid-parameters)
    (var-set verification-validity-period new-period)
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-employer (employer-id uint))
  (map-get? employers { employer-id: employer-id })
)

(define-read-only (get-employer-by-principal (employer principal))
  (match (map-get? employer-principals { employer: employer })
    employer-data (map-get? employers { employer-id: (get employer-id employer-data) })
    none
  )
)

(define-read-only (get-employment-record (record-id uint))
  (map-get? employment-records { record-id: record-id })
)

(define-read-only (get-worker-record (worker-commitment (buff 32)) (employer-id uint))
  (match (map-get? worker-records { worker-commitment: worker-commitment, employer-id: employer-id })
    record-data (map-get? employment-records { record-id: (get record-id record-data) })
    none
  )
)

(define-read-only (get-verification-proof (proof-id uint))
  (map-get? verification-proofs { proof-id: proof-id })
)

(define-read-only (get-proof-by-hash (proof-hash (buff 32)))
  (match (map-get? active-proofs { proof-hash: proof-hash })
    proof-data (map-get? verification-proofs { proof-id: (get proof-id proof-data) })
    none
  )
)

(define-read-only (get-worker-proof-count (worker-commitment (buff 32)))
  (default-to { count: u0 } (map-get? worker-proof-count { worker-commitment: worker-commitment }))
)

(define-read-only (get-verification-request (request-id uint))
  (map-get? verification-requests { request-id: request-id })
)

(define-read-only (is-employer-verified (employer-id uint))
  (match (map-get? employers { employer-id: employer-id })
    employer (ok (get verified employer))
    err-not-found
  )
)

(define-read-only (is-proof-valid (proof-hash (buff 32)))
  (match (map-get? active-proofs { proof-hash: proof-hash })
    proof-data
      (match (map-get? verification-proofs { proof-id: (get proof-id proof-data) })
        proof (ok (<= stacks-block-height (get expiry-block proof)))
        err-not-found
      )
    err-not-found
  )
)

(define-read-only (get-contract-info)
  (ok {
    total-employers: (- (var-get next-employer-id) u1),
    total-records: (- (var-get next-record-id) u1),
    total-proofs: (- (var-get next-proof-id) u1),
    verification-validity: (var-get verification-validity-period),
    contract-owner: contract-owner
  })
)

(define-read-only (calculate-record-commitment (worker-hash (buff 32)) (employer-hash (buff 32)))
  (ok (keccak256 (concat worker-hash employer-hash)))
)

;; title: employment-verifier
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

