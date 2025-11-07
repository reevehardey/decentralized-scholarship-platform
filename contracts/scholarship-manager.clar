;; Scholarship Manager Contract
;; Manages scholarship pools, applications, and distributions for a decentralized scholarship platform

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-POOL-NOT-FOUND (err u102))
(define-constant ERR-POOL-EXPIRED (err u103))
(define-constant ERR-POOL-INACTIVE (err u104))
(define-constant ERR-APPLICATION-NOT-FOUND (err u105))
(define-constant ERR-ALREADY-APPLIED (err u106))
(define-constant ERR-INSUFFICIENT-FUNDS (err u107))
(define-constant ERR-INVALID-STATUS (err u108))
(define-constant ERR-ALREADY-DISTRIBUTED (err u109))
(define-constant ERR-INVALID-CRITERIA (err u110))

(define-constant POOL-STATUS-ACTIVE u1)
(define-constant POOL-STATUS-INACTIVE u2)
(define-constant POOL-STATUS-EXPIRED u3)
(define-constant POOL-STATUS-COMPLETED u4)

(define-constant APPLICATION-STATUS-PENDING u1)
(define-constant APPLICATION-STATUS-APPROVED u2)
(define-constant APPLICATION-STATUS-REJECTED u3)
(define-constant APPLICATION-STATUS-DISTRIBUTED u4)

;; Data variables
(define-data-var pool-counter uint u0)
(define-data-var application-counter uint u0)
(define-data-var contract-owner principal tx-sender)

;; Data maps
(define-map scholarship-pools
  { pool-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    total-amount: uint,
    remaining-amount: uint,
    award-amount: uint,
    deadline: uint,
    min-gpa: uint,
    max-recipients: uint,
    current-recipients: uint,
    status: uint,
    created-at: uint,
  }
)

(define-map scholarship-applications
  { application-id: uint }
  {
    pool-id: uint,
    applicant: principal,
    gpa: uint,
    financial-need-score: uint,
    essay-hash: (string-ascii 64),
    documents-hash: (string-ascii 64),
    status: uint,
    applied-at: uint,
    reviewed-at: (optional uint),
    reviewer: (optional principal),
  }
)

(define-map pool-applications
  {
    pool-id: uint,
    applicant: principal,
  }
  { application-id: uint }
)

(define-map user-applications
  {
    user: principal,
    pool-id: uint,
  }
  { application-id: uint }
)

(define-map scholarship-distributions
  {
    pool-id: uint,
    recipient: principal,
  }
  {
    amount: uint,
    distributed-at: uint,
    application-id: uint,
  }
)

;; Private functions
(define-private (is-pool-active (pool-id uint))
  (match (map-get? scholarship-pools { pool-id: pool-id })
    pool (and
      (is-eq (get status pool) POOL-STATUS-ACTIVE)
      (>= (get deadline pool) stacks-block-height)
    )
    false
  )
)

(define-private (calculate-application-score
    (gpa uint)
    (financial-need uint)
  )
  (+ (* gpa u60) (* financial-need u40))
)

(define-private (is-authorized-reviewer (pool-id uint))
  (match (map-get? scholarship-pools { pool-id: pool-id })
    pool (or (is-eq tx-sender (get creator pool)) (is-eq tx-sender (var-get contract-owner)))
    false
  )
)

(define-private (update-pool-status (pool-id uint))
  (match (map-get? scholarship-pools { pool-id: pool-id })
    pool (let ((new-status (if (< (get deadline pool) stacks-block-height)
        POOL-STATUS-EXPIRED
        (if (is-eq (get remaining-amount pool) u0)
          POOL-STATUS-COMPLETED
          (if (>= (get current-recipients pool) (get max-recipients pool))
            POOL-STATUS-COMPLETED
            (get status pool)
          )
        )
      )))
      (map-set scholarship-pools { pool-id: pool-id }
        (merge pool { status: new-status })
      )
      (ok new-status)
    )
    (err ERR-POOL-NOT-FOUND)
  )
)

;; Public functions
(define-public (create-scholarship-pool
    (title (string-ascii 100))
    (description (string-ascii 500))
    (total-amount uint)
    (award-amount uint)
    (deadline uint)
    (min-gpa uint)
    (max-recipients uint)
  )
  (let ((pool-id (+ (var-get pool-counter) u1)))
    (asserts! (> total-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> award-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= award-amount total-amount) ERR-INVALID-AMOUNT)
    (asserts! (> deadline stacks-block-height) ERR-INVALID-CRITERIA)
    (asserts! (> max-recipients u0) ERR-INVALID-CRITERIA)
    (asserts! (<= min-gpa u400) ERR-INVALID-CRITERIA)
    ;; GPA out of 4.00 (400)

    (try! (stx-transfer? total-amount tx-sender (as-contract tx-sender)))

    (map-set scholarship-pools { pool-id: pool-id } {
      creator: tx-sender,
      title: title,
      description: description,
      total-amount: total-amount,
      remaining-amount: total-amount,
      award-amount: award-amount,
      deadline: deadline,
      min-gpa: min-gpa,
      max-recipients: max-recipients,
      current-recipients: u0,
      status: POOL-STATUS-ACTIVE,
      created-at: stacks-block-height,
    })

    (var-set pool-counter pool-id)
    (ok pool-id)
  )
)

(define-public (apply-for-scholarship
    (pool-id uint)
    (gpa uint)
    (financial-need-score uint)
    (essay-hash (string-ascii 64))
    (documents-hash (string-ascii 64))
  )
  (let (
      (application-id (+ (var-get application-counter) u1))
      (existing-application (map-get? user-applications {
        user: tx-sender,
        pool-id: pool-id,
      }))
    )
    (asserts! (is-none existing-application) ERR-ALREADY-APPLIED)
    (asserts! (is-pool-active pool-id) ERR-POOL-INACTIVE)

    (match (map-get? scholarship-pools { pool-id: pool-id })
      pool (begin
        (asserts! (>= gpa (get min-gpa pool)) ERR-INVALID-CRITERIA)
        (asserts! (<= gpa u400) ERR-INVALID-CRITERIA) ;; Max GPA 4.00
        (asserts! (<= financial-need-score u100) ERR-INVALID-CRITERIA) ;; Max score 100

        (map-set scholarship-applications { application-id: application-id } {
          pool-id: pool-id,
          applicant: tx-sender,
          gpa: gpa,
          financial-need-score: financial-need-score,
          essay-hash: essay-hash,
          documents-hash: documents-hash,
          status: APPLICATION-STATUS-PENDING,
          applied-at: stacks-block-height,
          reviewed-at: none,
          reviewer: none,
        })

        (map-set pool-applications {
          pool-id: pool-id,
          applicant: tx-sender,
        } { application-id: application-id }
        )

        (map-set user-applications {
          user: tx-sender,
          pool-id: pool-id,
        } { application-id: application-id }
        )

        (var-set application-counter application-id)
        (ok application-id)
      )
      ERR-POOL-NOT-FOUND
    )
  )
)

(define-public (review-application
    (application-id uint)
    (approved bool)
  )
  (match (map-get? scholarship-applications { application-id: application-id })
    application (begin
      (asserts! (is-authorized-reviewer (get pool-id application))
        ERR-NOT-AUTHORIZED
      )
      (asserts! (is-eq (get status application) APPLICATION-STATUS-PENDING)
        ERR-INVALID-STATUS
      )

      (let ((new-status (if approved
          APPLICATION-STATUS-APPROVED
          APPLICATION-STATUS-REJECTED
        )))
        (map-set scholarship-applications { application-id: application-id }
          (merge application {
            status: new-status,
            reviewed-at: (some stacks-block-height),
            reviewer: (some tx-sender),
          })
        )
        (ok new-status)
      )
    )
    ERR-APPLICATION-NOT-FOUND
  )
)

(define-public (distribute-scholarship (application-id uint))
  (match (map-get? scholarship-applications { application-id: application-id })
    application (let (
        (pool-id (get pool-id application))
        (recipient (get applicant application))
      )
      (asserts! (is-authorized-reviewer pool-id) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status application) APPLICATION-STATUS-APPROVED)
        ERR-INVALID-STATUS
      )
      (asserts!
        (is-none (map-get? scholarship-distributions {
          pool-id: pool-id,
          recipient: recipient,
        }))
        ERR-ALREADY-DISTRIBUTED
      )

      (match (map-get? scholarship-pools { pool-id: pool-id })
        pool (let ((award-amount (get award-amount pool)))
          (asserts! (>= (get remaining-amount pool) award-amount)
            ERR-INSUFFICIENT-FUNDS
          )
          (asserts! (< (get current-recipients pool) (get max-recipients pool))
            ERR-INVALID-STATUS
          )

          (try! (as-contract (stx-transfer? award-amount tx-sender recipient)))

          (map-set scholarship-pools { pool-id: pool-id }
            (merge pool {
              remaining-amount: (- (get remaining-amount pool) award-amount),
              current-recipients: (+ (get current-recipients pool) u1),
            })
          )

          (map-set scholarship-applications { application-id: application-id }
            (merge application { status: APPLICATION-STATUS-DISTRIBUTED })
          )

          (map-set scholarship-distributions {
            pool-id: pool-id,
            recipient: recipient,
          } {
            amount: award-amount,
            distributed-at: stacks-block-height,
            application-id: application-id,
          })

          (let ((status-result (update-pool-status pool-id)))
            (ok award-amount)
          )
        )
        ERR-POOL-NOT-FOUND
      )
    )
    ERR-APPLICATION-NOT-FOUND
  )
)

;; Read-only functions
(define-read-only (get-pool-info (pool-id uint))
  (map-get? scholarship-pools { pool-id: pool-id })
)

(define-read-only (get-application-info (application-id uint))
  (map-get? scholarship-applications { application-id: application-id })
)

(define-read-only (get-user-application
    (user principal)
    (pool-id uint)
  )
  (map-get? user-applications {
    user: user,
    pool-id: pool-id,
  })
)

(define-read-only (get-distribution-info
    (pool-id uint)
    (recipient principal)
  )
  (map-get? scholarship-distributions {
    pool-id: pool-id,
    recipient: recipient,
  })
)

(define-read-only (get-pool-counter)
  (var-get pool-counter)
)

(define-read-only (get-application-counter)
  (var-get application-counter)
)

(define-read-only (calculate-score
    (gpa uint)
    (financial-need uint)
  )
  (calculate-application-score gpa financial-need)
)

(define-constant ERR-VAULT-NOT-SET (err u500))
(define-constant ERR-VAULT-ALREADY-SET (err u501))
(define-constant ERR-ZERO-AMOUNT (err u502))

(define-data-var donation-vault (optional principal) none)
(define-data-var total-donated uint u0)
(define-map donor-contributions
  { donor: principal }
  { amount: uint }
)

(define-public (init-donation-vault (vault-principal principal))
  (if (is-none (var-get donation-vault))
    (begin
      (var-set donation-vault (some vault-principal))
      (ok true)
    )
    ERR-VAULT-ALREADY-SET
  )
)

(define-public (donate (amount uint))
  (let ((vault-opt (var-get donation-vault)))
    (asserts! (is-some vault-opt) ERR-VAULT-NOT-SET)
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (let ((vault-addr (unwrap-panic vault-opt)))
      (try! (stx-transfer? amount tx-sender vault-addr))
      (let ((current-contribution (get amount
          (default-to { amount: u0 }
            (map-get? donor-contributions { donor: tx-sender })
          ))))
        (map-set donor-contributions { donor: tx-sender } { amount: (+ current-contribution amount) })
        (var-set total-donated (+ (var-get total-donated) amount))
        (ok true)
      )
    )
  )
)

(define-read-only (get-donation-vault)
  (var-get donation-vault)
)

(define-read-only (get-total-donated)
  (var-get total-donated)
)

(define-read-only (get-donor-contribution (donor principal))
  (get amount
    (default-to { amount: u0 } (map-get? donor-contributions { donor: donor }))
  )
)
