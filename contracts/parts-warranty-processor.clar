;; title: parts-warranty-processor
;; version: 1.0.0
;; summary: Supply chain platform for automotive warranty claim processing
;; description: Manages defective part returns, warranty claims, defect verification, and manufacturer reimbursement

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u200))
(define-constant err-claim-not-found (err u201))
(define-constant err-invalid-status (err u202))
(define-constant err-already-processed (err u203))
(define-constant err-invalid-data (err u204))
(define-constant err-rma-not-found (err u205))
(define-constant err-defect-not-verified (err u206))
(define-constant err-claim-already-exists (err u207))

;; Claim Status Constants
(define-constant status-submitted u1)
(define-constant status-authorized u2)
(define-constant status-verified u3)
(define-constant status-approved u4)
(define-constant status-rejected u5)
(define-constant status-paid u6)
(define-constant status-closed u7)

;; Data Variables
(define-data-var claim-counter uint u0)
(define-data-var rma-counter uint u0)
(define-data-var defect-counter uint u0)

;; Data Maps

;; Warranty Claims
(define-map warranty-claims
  { claim-id: uint }
  {
    claimant: principal,
    part-number: (string-ascii 50),
    part-name: (string-ascii 100),
    serial-number: (string-ascii 50),
    purchase-date: uint,
    failure-date: uint,
    defect-description: (string-ascii 500),
    claim-amount: uint,
    status: uint,
    submitted-at: uint,
    manufacturer: (string-ascii 100)
  }
)

;; Return Merchandise Authorizations
(define-map return-authorizations
  { rma-id: uint }
  {
    claim-id: uint,
    rma-number: (string-ascii 50),
    authorized-by: principal,
    authorization-date: uint,
    return-address: (string-ascii 200),
    shipping-carrier: (string-ascii 50),
    tracking-number: (string-ascii 100),
    received: bool,
    received-date: uint
  }
)

;; Defect Verifications
(define-map defect-verifications
  { defect-id: uint }
  {
    claim-id: uint,
    inspector: principal,
    defect-type: (string-ascii 100),
    severity: uint,
    verified: bool,
    verification-date: uint,
    technical-notes: (string-ascii 500),
    warranty-valid: bool,
    root-cause: (string-ascii 200)
  }
)

;; Reimbursements
(define-map reimbursements
  { claim-id: uint }
  {
    reimbursement-amount: uint,
    reimbursement-type: uint,
    calculated-at: uint,
    approved-by: principal,
    payment-processed: bool,
    payment-date: uint,
    transaction-id: (string-ascii 100)
  }
)

;; Authorized Parties (manufacturers, distributors, inspectors)
(define-map authorized-parties
  { party: principal }
  { role: uint, active: bool }
)

;; Claim to RMA mapping
(define-map claim-rma-link
  { claim-id: uint }
  { rma-id: uint }
)

;; Claim to Defect mapping
(define-map claim-defect-link
  { claim-id: uint }
  { defect-id: uint }
)

;; Public Functions

;; Submit a new warranty claim
(define-public (submit-claim
  (part-number (string-ascii 50))
  (part-name (string-ascii 100))
  (serial-number (string-ascii 50))
  (purchase-date uint)
  (failure-date uint)
  (defect-description (string-ascii 500))
  (claim-amount uint)
  (manufacturer (string-ascii 100)))
  (let
    (
      (claim-id (+ (var-get claim-counter) u1))
    )
    (asserts! (> claim-amount u0) err-invalid-data)
    (asserts! (>= failure-date purchase-date) err-invalid-data)
    (map-set warranty-claims
      { claim-id: claim-id }
      {
        claimant: tx-sender,
        part-number: part-number,
        part-name: part-name,
        serial-number: serial-number,
        purchase-date: purchase-date,
        failure-date: failure-date,
        defect-description: defect-description,
        claim-amount: claim-amount,
        status: status-submitted,
        submitted-at: stacks-block-height,
        manufacturer: manufacturer
      }
    )
    (var-set claim-counter claim-id)
    (ok claim-id)
  )
)

;; Authorize return and generate RMA
(define-public (authorize-return
  (claim-id uint)
  (rma-number (string-ascii 50))
  (return-address (string-ascii 200))
  (shipping-carrier (string-ascii 50)))
  (let
    (
      (claim (unwrap! (map-get? warranty-claims { claim-id: claim-id }) err-claim-not-found))
      (rma-id (+ (var-get rma-counter) u1))
    )
    (asserts! (is-authorized-party tx-sender) err-not-authorized)
    (asserts! (is-eq (get status claim) status-submitted) err-invalid-status)
    (map-set return-authorizations
      { rma-id: rma-id }
      {
        claim-id: claim-id,
        rma-number: rma-number,
        authorized-by: tx-sender,
        authorization-date: stacks-block-height,
        return-address: return-address,
        shipping-carrier: shipping-carrier,
        tracking-number: "",
        received: false,
        received-date: u0
      }
    )
    (map-set claim-rma-link
      { claim-id: claim-id }
      { rma-id: rma-id }
    )
    (map-set warranty-claims
      { claim-id: claim-id }
      (merge claim { status: status-authorized })
    )
    (var-set rma-counter rma-id)
    (ok rma-id)
  )
)

;; Update return shipment tracking
(define-public (update-tracking
  (rma-id uint)
  (tracking-number (string-ascii 100)))
  (let
    (
      (rma (unwrap! (map-get? return-authorizations { rma-id: rma-id }) err-rma-not-found))
    )
    (asserts! (is-eq (get claimant (unwrap! (map-get? warranty-claims { claim-id: (get claim-id rma) }) err-claim-not-found)) tx-sender) err-not-authorized)
    (map-set return-authorizations
      { rma-id: rma-id }
      (merge rma { tracking-number: tracking-number })
    )
    (ok true)
  )
)

;; Mark return as received
(define-public (mark-received (rma-id uint))
  (let
    (
      (rma (unwrap! (map-get? return-authorizations { rma-id: rma-id }) err-rma-not-found))
    )
    (asserts! (is-authorized-party tx-sender) err-not-authorized)
    (map-set return-authorizations
      { rma-id: rma-id }
      (merge rma { received: true, received-date: stacks-block-height })
    )
    (ok true)
  )
)

;; Verify defect and record inspection
(define-public (verify-defect
  (claim-id uint)
  (defect-type (string-ascii 100))
  (severity uint)
  (verified bool)
  (technical-notes (string-ascii 500))
  (warranty-valid bool)
  (root-cause (string-ascii 200)))
  (let
    (
      (claim (unwrap! (map-get? warranty-claims { claim-id: claim-id }) err-claim-not-found))
      (defect-id (+ (var-get defect-counter) u1))
    )
    (asserts! (is-authorized-party tx-sender) err-not-authorized)
    (asserts! (is-eq (get status claim) status-authorized) err-invalid-status)
    (asserts! (and (>= severity u1) (<= severity u5)) err-invalid-data)
    (map-set defect-verifications
      { defect-id: defect-id }
      {
        claim-id: claim-id,
        inspector: tx-sender,
        defect-type: defect-type,
        severity: severity,
        verified: verified,
        verification-date: stacks-block-height,
        technical-notes: technical-notes,
        warranty-valid: warranty-valid,
        root-cause: root-cause
      }
    )
    (map-set claim-defect-link
      { claim-id: claim-id }
      { defect-id: defect-id }
    )
    (map-set warranty-claims
      { claim-id: claim-id }
      (merge claim { status: status-verified })
    )
    (var-set defect-counter defect-id)
    (ok defect-id)
  )
)

;; Calculate reimbursement amount
(define-public (calculate-reimbursement
  (claim-id uint)
  (reimbursement-type uint))
  (let
    (
      (claim (unwrap! (map-get? warranty-claims { claim-id: claim-id }) err-claim-not-found))
      (defect-link (unwrap! (map-get? claim-defect-link { claim-id: claim-id }) err-defect-not-verified))
      (defect (unwrap! (map-get? defect-verifications { defect-id: (get defect-id defect-link) }) err-defect-not-verified))
      (base-amount (get claim-amount claim))
      (reimbursement-amount (calculate-amount base-amount reimbursement-type (get warranty-valid defect)))
    )
    (asserts! (is-authorized-party tx-sender) err-not-authorized)
    (asserts! (is-eq (get status claim) status-verified) err-invalid-status)
    (asserts! (get verified defect) err-defect-not-verified)
    (map-set reimbursements
      { claim-id: claim-id }
      {
        reimbursement-amount: reimbursement-amount,
        reimbursement-type: reimbursement-type,
        calculated-at: stacks-block-height,
        approved-by: tx-sender,
        payment-processed: false,
        payment-date: u0,
        transaction-id: ""
      }
    )
    (ok reimbursement-amount)
  )
)

;; Approve claim
(define-public (approve-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? warranty-claims { claim-id: claim-id }) err-claim-not-found))
    )
    (asserts! (is-authorized-party tx-sender) err-not-authorized)
    (asserts! (is-eq (get status claim) status-verified) err-invalid-status)
    (map-set warranty-claims
      { claim-id: claim-id }
      (merge claim { status: status-approved })
    )
    (ok true)
  )
)

;; Reject claim
(define-public (reject-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? warranty-claims { claim-id: claim-id }) err-claim-not-found))
    )
    (asserts! (is-authorized-party tx-sender) err-not-authorized)
    (asserts! (or (is-eq (get status claim) status-submitted) (is-eq (get status claim) status-verified)) err-invalid-status)
    (map-set warranty-claims
      { claim-id: claim-id }
      (merge claim { status: status-rejected })
    )
    (ok true)
  )
)

;; Process payment
(define-public (process-payment
  (claim-id uint)
  (transaction-id (string-ascii 100)))
  (let
    (
      (claim (unwrap! (map-get? warranty-claims { claim-id: claim-id }) err-claim-not-found))
      (reimbursement (unwrap! (map-get? reimbursements { claim-id: claim-id }) err-claim-not-found))
    )
    (asserts! (is-authorized-party tx-sender) err-not-authorized)
    (asserts! (is-eq (get status claim) status-approved) err-invalid-status)
    (asserts! (not (get payment-processed reimbursement)) err-already-processed)
    (map-set reimbursements
      { claim-id: claim-id }
      (merge reimbursement {
        payment-processed: true,
        payment-date: stacks-block-height,
        transaction-id: transaction-id
      })
    )
    (map-set warranty-claims
      { claim-id: claim-id }
      (merge claim { status: status-paid })
    )
    (ok true)
  )
)

;; Close claim
(define-public (close-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? warranty-claims { claim-id: claim-id }) err-claim-not-found))
    )
    (asserts! (is-authorized-party tx-sender) err-not-authorized)
    (asserts! (or (is-eq (get status claim) status-paid) (is-eq (get status claim) status-rejected)) err-invalid-status)
    (map-set warranty-claims
      { claim-id: claim-id }
      (merge claim { status: status-closed })
    )
    (ok true)
  )
)

;; Authorize a party (manufacturer, distributor, inspector)
(define-public (authorize-party (party principal) (role uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (map-set authorized-parties
      { party: party }
      { role: role, active: true }
    )
    (ok true)
  )
)

;; Deauthorize a party
(define-public (deauthorize-party (party principal))
  (let
    (
      (party-info (unwrap! (map-get? authorized-parties { party: party }) err-not-authorized))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (map-set authorized-parties
      { party: party }
      (merge party-info { active: false })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get claim details
(define-read-only (get-claim-details (claim-id uint))
  (ok (map-get? warranty-claims { claim-id: claim-id }))
)

;; Get claim status
(define-read-only (get-claim-status (claim-id uint))
  (ok (get status (unwrap! (map-get? warranty-claims { claim-id: claim-id }) err-claim-not-found)))
)

;; Get RMA details
(define-read-only (get-return-authorization (rma-id uint))
  (ok (map-get? return-authorizations { rma-id: rma-id }))
)

;; Get RMA by claim
(define-read-only (get-rma-by-claim (claim-id uint))
  (let
    (
      (rma-link (unwrap! (map-get? claim-rma-link { claim-id: claim-id }) err-rma-not-found))
    )
    (ok (map-get? return-authorizations { rma-id: (get rma-id rma-link) }))
  )
)

;; Get defect verification
(define-read-only (get-defect-verification (defect-id uint))
  (ok (map-get? defect-verifications { defect-id: defect-id }))
)

;; Get defect by claim
(define-read-only (get-defect-by-claim (claim-id uint))
  (let
    (
      (defect-link (unwrap! (map-get? claim-defect-link { claim-id: claim-id }) err-defect-not-verified))
    )
    (ok (map-get? defect-verifications { defect-id: (get defect-id defect-link) }))
  )
)

;; Get reimbursement details
(define-read-only (get-reimbursement (claim-id uint))
  (ok (map-get? reimbursements { claim-id: claim-id }))
)

;; Get claim counter
(define-read-only (get-claim-count)
  (ok (var-get claim-counter))
)

;; Get RMA counter
(define-read-only (get-rma-count)
  (ok (var-get rma-counter))
)

;; Get defect counter
(define-read-only (get-defect-count)
  (ok (var-get defect-counter))
)

;; Check if party is authorized
(define-read-only (is-party-authorized (party principal))
  (ok (is-authorized-party party))
)

;; Private Functions

;; Check if caller is authorized
(define-private (is-authorized-party (party principal))
  (default-to false (get active (map-get? authorized-parties { party: party })))
)

;; Calculate reimbursement amount based on type and warranty validity
(define-private (calculate-amount (base-amount uint) (reimbursement-type uint) (warranty-valid bool))
  (if (not warranty-valid)
    u0
    (if (is-eq reimbursement-type u1)
      base-amount
      (if (is-eq reimbursement-type u2)
        (/ (* base-amount u75) u100)
        (if (is-eq reimbursement-type u3)
          (/ (* base-amount u50) u100)
          u0
        )
      )
    )
  )
)

