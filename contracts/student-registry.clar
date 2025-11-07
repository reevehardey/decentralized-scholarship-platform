;; Student Registry Contract
;; Manages verified student profiles and academic credentials for scholarship platform

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-STUDENT-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-REGISTERED (err u202))
(define-constant ERR-INVALID-DATA (err u203))
(define-constant ERR-NOT-VERIFIED (err u204))
(define-constant ERR-VERIFICATION-PENDING (err u205))
(define-constant ERR-INVALID-SCORE (err u206))
(define-constant ERR-DOCUMENT-EXISTS (err u207))
(define-constant ERR-INVALID-INSTITUTION (err u208))

(define-constant VERIFICATION-STATUS-PENDING u1)
(define-constant VERIFICATION-STATUS-VERIFIED u2)
(define-constant VERIFICATION-STATUS-REJECTED u3)
(define-constant VERIFICATION-STATUS-SUSPENDED u4)

(define-constant DOCUMENT-TYPE-TRANSCRIPT u1)
(define-constant DOCUMENT-TYPE-ENROLLMENT u2)
(define-constant DOCUMENT-TYPE-FINANCIAL-AID u3)
(define-constant DOCUMENT-TYPE-IDENTITY u4)

;; Data variables
(define-data-var student-counter uint u0)
(define-data-var contract-owner principal tx-sender)
(define-data-var verification-fee uint u1000000) ;; 1 STX in microSTX

;; Data maps
(define-map student-profiles
  { student: principal }
  {
    student-id: uint,
    first-name: (string-ascii 50),
    last-name: (string-ascii 50),
    email-hash: (string-ascii 64),
    date-of-birth: uint,
    institution: (string-ascii 100),
    major: (string-ascii 100),
    current-gpa: uint,
    enrollment-year: uint,
    graduation-year: uint,
    verification-status: uint,
    financial-need-score: uint,
    registered-at: uint,
    verified-at: (optional uint),
    verifier: (optional principal),
  }
)

(define-map student-documents
  {
    student: principal,
    document-type: uint,
  }
  {
    document-hash: (string-ascii 64),
    uploaded-at: uint,
    verified: bool,
    verification-notes: (optional (string-ascii 200)),
  }
)

(define-map academic-records
  {
    student: principal,
    semester: uint,
  }
  {
    gpa: uint,
    credits-completed: uint,
    total-credits: uint,
    courses: (list 10 (string-ascii 20)),
    grades: (list 10 uint),
    recorded-at: uint,
  }
)

(define-map institution-verifiers
  { institution: (string-ascii 100) }
  {
    verifier: principal,
    active: bool,
    verified-count: uint,
  }
)

(define-map student-achievements
  {
    student: principal,
    achievement-id: uint,
  }
  {
    title: (string-ascii 100),
    description: (string-ascii 200),
    category: (string-ascii 50),
    date-received: uint,
    verified: bool,
  }
)

(define-map verification-requests
  { request-id: uint }
  {
    student: principal,
    requested-at: uint,
    documents-submitted: (list 5 uint),
    status: uint,
    reviewer: (optional principal),
    review-notes: (optional (string-ascii 300)),
  }
)

;; Private functions
(define-private (is-valid-gpa (gpa uint))
  (and (>= gpa u0) (<= gpa u400))
  ;; 0.00 to 4.00 scale (multiplied by 100)
)

(define-private (is-valid-year (year uint))
  (and (>= year u1990) (<= year u2050))
)

(define-private (is-authorized-verifier (institution (string-ascii 100)))
  (match (map-get? institution-verifiers { institution: institution })
    verifier-info (and (is-eq tx-sender (get verifier verifier-info)) (get active verifier-info))
    (is-eq tx-sender (var-get contract-owner))
  )
)

(define-private (calculate-financial-need
    (family-income uint)
    (family-size uint)
    (education-cost uint)
  )
  (let (
      (income-ratio (/ (* family-income u100) education-cost))
      (size-factor (if (> family-size u4)
        u120
        (+ u80 (* family-size u10))
      ))
      (base-score (- u100 (/ (* income-ratio u100) size-factor)))
    )
    (if (> base-score u100)
      u100
      (if (< base-score u0)
        u0
        base-score
      )
    )
  )
)
(define-private (update-gpa-average
    (student principal)
    (new-gpa uint)
  )
  (match (map-get? student-profiles { student: student })
    profile (let (
        (current-gpa (get current-gpa profile))
        (updated-gpa (/ (+ current-gpa new-gpa) u2))
      )
      (map-set student-profiles { student: student }
        (merge profile { current-gpa: updated-gpa })
      )
      (ok updated-gpa)
    )
    (err ERR-STUDENT-NOT-FOUND)
  )
)

;; Public functions
(define-public (register-student
    (first-name (string-ascii 50))
    (last-name (string-ascii 50))
    (email-hash (string-ascii 64))
    (date-of-birth uint)
    (institution (string-ascii 100))
    (major (string-ascii 100))
    (current-gpa uint)
    (enrollment-year uint)
    (graduation-year uint)
  )
  (let (
      (student-id (+ (var-get student-counter) u1))
      (existing-profile (map-get? student-profiles { student: tx-sender }))
    )
    (asserts! (is-none existing-profile) ERR-ALREADY-REGISTERED)
    (asserts! (is-valid-gpa current-gpa) ERR-INVALID-DATA)
    (asserts! (is-valid-year enrollment-year) ERR-INVALID-DATA)
    (asserts! (is-valid-year graduation-year) ERR-INVALID-DATA)
    (asserts! (< enrollment-year graduation-year) ERR-INVALID-DATA)

    (map-set student-profiles { student: tx-sender } {
      student-id: student-id,
      first-name: first-name,
      last-name: last-name,
      email-hash: email-hash,
      date-of-birth: date-of-birth,
      institution: institution,
      major: major,
      current-gpa: current-gpa,
      enrollment-year: enrollment-year,
      graduation-year: graduation-year,
      verification-status: VERIFICATION-STATUS-PENDING,
      financial-need-score: u0,
      registered-at: stacks-block-height,
      verified-at: none,
      verifier: none,
    })

    (var-set student-counter student-id)
    (ok student-id)
  )
)

(define-public (upload-document
    (document-type uint)
    (document-hash (string-ascii 64))
  )
  (let ((existing-doc (map-get? student-documents {
      student: tx-sender,
      document-type: document-type,
    })))
    (asserts! (is-some (map-get? student-profiles { student: tx-sender }))
      ERR-STUDENT-NOT-FOUND
    )
    (asserts! (<= document-type DOCUMENT-TYPE-IDENTITY) ERR-INVALID-DATA)
    (asserts! (>= document-type DOCUMENT-TYPE-TRANSCRIPT) ERR-INVALID-DATA)

    (map-set student-documents {
      student: tx-sender,
      document-type: document-type,
    } {
      document-hash: document-hash,
      uploaded-at: stacks-block-height,
      verified: false,
      verification-notes: none,
    })

    (ok true)
  )
)

(define-public (verify-student
    (student principal)
    (approved bool)
    (notes (optional (string-ascii 200)))
  )
  (match (map-get? student-profiles { student: student })
    profile (let ((institution (get institution profile)))
      (asserts! (is-authorized-verifier institution) ERR-NOT-AUTHORIZED)
      (asserts!
        (is-eq (get verification-status profile) VERIFICATION-STATUS-PENDING)
        ERR-INVALID-DATA
      )

      (let ((new-status (if approved
          VERIFICATION-STATUS-VERIFIED
          VERIFICATION-STATUS-REJECTED
        )))
        (map-set student-profiles { student: student }
          (merge profile {
            verification-status: new-status,
            verified-at: (some stacks-block-height),
            verifier: (some tx-sender),
          })
        )

        ;; Update institution verifier count
        (match (map-get? institution-verifiers { institution: institution })
          verifier-info (map-set institution-verifiers { institution: institution }
            (merge verifier-info { verified-count: (+ (get verified-count verifier-info) u1) })
          )
          true
        )

        (ok new-status)
      )
    )
    ERR-STUDENT-NOT-FOUND
  )
)

(define-public (update-financial-status
    (family-income uint)
    (family-size uint)
    (education-cost uint)
  )
  (match (map-get? student-profiles { student: tx-sender })
    profile (let ((need-score (calculate-financial-need family-income family-size education-cost)))
      (asserts!
        (is-eq (get verification-status profile) VERIFICATION-STATUS-VERIFIED)
        ERR-NOT-VERIFIED
      )

      (map-set student-profiles { student: tx-sender }
        (merge profile { financial-need-score: need-score })
      )

      (ok need-score)
    )
    ERR-STUDENT-NOT-FOUND
  )
)

(define-public (record-semester-grades
    (semester uint)
    (gpa uint)
    (credits-completed uint)
    (total-credits uint)
    (courses (list 10 (string-ascii 20)))
    (grades (list 10 uint))
  )
  (begin
    (asserts! (is-some (map-get? student-profiles { student: tx-sender }))
      ERR-STUDENT-NOT-FOUND
    )
    (asserts! (is-valid-gpa gpa) ERR-INVALID-SCORE)
    (asserts! (<= credits-completed total-credits) ERR-INVALID-DATA)

    (map-set academic-records {
      student: tx-sender,
      semester: semester,
    } {
      gpa: gpa,
      credits-completed: credits-completed,
      total-credits: total-credits,
      courses: courses,
      grades: grades,
      recorded-at: stacks-block-height,
    })

    ;; Update overall GPA
    (let ((gpa-result (update-gpa-average tx-sender gpa)))
      (ok true)
    )
  )
)

(define-public (add-achievement
    (achievement-id uint)
    (title (string-ascii 100))
    (description (string-ascii 200))
    (category (string-ascii 50))
    (date-received uint)
  )
  (begin
    (asserts! (is-some (map-get? student-profiles { student: tx-sender }))
      ERR-STUDENT-NOT-FOUND
    )
    (asserts! (is-valid-year date-received) ERR-INVALID-DATA)

    (map-set student-achievements {
      student: tx-sender,
      achievement-id: achievement-id,
    } {
      title: title,
      description: description,
      category: category,
      date-received: date-received,
      verified: false,
    })

    (ok true)
  )
)

(define-public (add-institution-verifier
    (institution (string-ascii 100))
    (verifier principal)
  )
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)

    (map-set institution-verifiers { institution: institution } {
      verifier: verifier,
      active: true,
      verified-count: u0,
    })

    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-student-profile (student principal))
  (map-get? student-profiles { student: student })
)

(define-read-only (get-student-document
    (student principal)
    (document-type uint)
  )
  (map-get? student-documents {
    student: student,
    document-type: document-type,
  })
)

(define-read-only (get-academic-record
    (student principal)
    (semester uint)
  )
  (map-get? academic-records {
    student: student,
    semester: semester,
  })
)

(define-read-only (get-student-achievement
    (student principal)
    (achievement-id uint)
  )
  (map-get? student-achievements {
    student: student,
    achievement-id: achievement-id,
  })
)

(define-read-only (get-institution-verifier (institution (string-ascii 100)))
  (map-get? institution-verifiers { institution: institution })
)

(define-read-only (is-student-verified (student principal))
  (match (map-get? student-profiles { student: student })
    profile (is-eq (get verification-status profile) VERIFICATION-STATUS-VERIFIED)
    false
  )
)

(define-read-only (get-student-counter)
  (var-get student-counter)
)

(define-read-only (calculate-need-score
    (family-income uint)
    (family-size uint)
    (education-cost uint)
  )
  (calculate-financial-need family-income family-size education-cost)
)
