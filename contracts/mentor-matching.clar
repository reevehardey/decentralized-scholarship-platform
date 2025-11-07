;; Mentor Matching System Contract
;; Independent mentorship matching system for the scholarship platform
;; Connects students with verified mentors based on expertise and availability

;; Error constants with unique error codes for mentor matching
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-MENTOR-NOT-FOUND (err u301))
(define-constant ERR-STUDENT-NOT-FOUND (err u302))
(define-constant ERR-ALREADY-REGISTERED (err u303))
(define-constant ERR-INVALID-DATA (err u304))
(define-constant ERR-MATCH-NOT-FOUND (err u305))
(define-constant ERR-ALREADY-MATCHED (err u306))
(define-constant ERR-INVALID-STATUS (err u307))
(define-constant ERR-CAPACITY-EXCEEDED (err u308))
(define-constant ERR-INVALID-RATING (err u309))
(define-constant ERR-SESSION-NOT-FOUND (err u310))

;; Status constants for mentor availability
(define-constant MENTOR-STATUS-AVAILABLE u1)
(define-constant MENTOR-STATUS-BUSY u2)
(define-constant MENTOR-STATUS-INACTIVE u3)

;; Match status constants
(define-constant MATCH-STATUS-PENDING u1)
(define-constant MATCH-STATUS-ACTIVE u2)
(define-constant MATCH-STATUS-COMPLETED u3)
(define-constant MATCH-STATUS-CANCELLED u4)

;; Session status constants
(define-constant SESSION-STATUS-SCHEDULED u1)
(define-constant SESSION-STATUS-COMPLETED u2)
(define-constant SESSION-STATUS-CANCELLED u3)

;; Data variables
(define-data-var mentor-counter uint u0)
(define-data-var match-counter uint u0)
(define-data-var session-counter uint u0)
(define-data-var contract-owner principal tx-sender)
(define-data-var platform-fee uint u10000) ;; 0.01 STX in microSTX

;; Mentor profiles with expertise and availability
(define-map mentor-profiles
    { mentor: principal }
    {
        mentor-id: uint,
        name: (string-ascii 100),
        expertise-areas: (list 5 (string-ascii 50)),
        institution: (string-ascii 100),
        years-experience: uint,
        max-mentees: uint,
        current-mentees: uint,
        hourly-rate: uint,
        availability-hours: uint,
        bio: (string-ascii 300),
        status: uint,
        rating: uint,
        total-sessions: uint,
        registered-at: uint,
        verified: bool,
        contact-hash: (string-ascii 64),
    }
)

;; Student mentorship preferences and status
(define-map student-mentorship
    { student: principal }
    {
        preferred-areas: (list 3 (string-ascii 50)),
        learning-goals: (string-ascii 200),
        time-commitment: uint,
        budget: uint,
        active-matches: uint,
        max-mentors: uint,
        registered-at: uint,
        total-sessions: uint,
    }
)

;; Active mentorship matches
(define-map mentorship-matches
    { match-id: uint }
    {
        mentor: principal,
        student: principal,
        subject-area: (string-ascii 50),
        start-date: uint,
        duration-weeks: uint,
        status: uint,
        weekly-hours: uint,
        total-payment: uint,
        created-at: uint,
        completed-at: (optional uint),
    }
)

;; Individual mentoring sessions
(define-map mentoring-sessions
    { session-id: uint }
    {
        match-id: uint,
        mentor: principal,
        student: principal,
        scheduled-at: uint,
        duration-minutes: uint,
        topic: (string-ascii 100),
        status: uint,
        notes-hash: (optional (string-ascii 64)),
        student-rating: (optional uint),
        mentor-rating: (optional uint),
    }
)

;; Mentor expertise ratings by subject area
(define-map mentor-expertise
    {
        mentor: principal,
        subject: (string-ascii 50),
    }
    {
        proficiency-level: uint,
        endorsements: uint,
        sessions-completed: uint,
        average-rating: uint,
    }
)

;; Match requests from students
(define-map match-requests
    {
        student: principal,
        preferred-area: (string-ascii 50),
    }
    {
        request-id: uint,
        budget: uint,
        urgency: uint,
        description: (string-ascii 200),
        requested-at: uint,
        matched: bool,
    }
)

;; Payment escrow for mentorship sessions
(define-map session-payments
    { session-id: uint }
    {
        amount: uint,
        deposited-by: principal,
        released: bool,
        deposited-at: uint,
        released-at: (optional uint),
    }
)

;; Private functions
(define-private (is-valid-rating (rating uint))
    (and (>= rating u1) (<= rating u5))
)

(define-private (calculate-compatibility-score
        (mentor principal)
        (student principal)
    )
    (let (
            (mentor-profile (unwrap! (map-get? mentor-profiles { mentor: mentor }) u0))
            (student-prefs (unwrap! (map-get? student-mentorship { student: student }) u0))
            (mentor-areas (get expertise-areas mentor-profile))
            (student-areas (get preferred-areas student-prefs))
        )
        ;; Simple compatibility scoring based on expertise overlap
        ;; In a real implementation, this would be more sophisticated
        (if (> (len (filter is-matching-area (zip mentor-areas student-areas)))
                u0
            )
            u85 ;; High compatibility
            u45 ;; Low compatibility
        )
    )
)

(define-private (is-matching-area (area-pair {
    mentor-area: (string-ascii 50),
    student-area: (string-ascii 50),
}))
    (is-eq (get mentor-area area-pair) (get student-area area-pair))
)

(define-private (zip
        (list1 (list 5 (string-ascii 50)))
        (list2 (list 3 (string-ascii 50)))
    )
    ;; Simplified zip function for demonstration
    ;; Returns a list of paired elements
    (list
        {
            mentor-area: (unwrap-panic (element-at list1 u0)),
            student-area: (unwrap-panic (element-at list2 u0)),
        }
        {
            mentor-area: (unwrap-panic (element-at list1 u1)),
            student-area: (unwrap-panic (element-at list2 u1)),
        }
    )
)

(define-private (update-mentor-rating
        (mentor principal)
        (new-rating uint)
    )
    (match (map-get? mentor-profiles { mentor: mentor })
        profile (let (
                (current-rating (get rating profile))
                (total-sessions (get total-sessions profile))
                (updated-rating (/ (+ (* current-rating total-sessions) new-rating)
                    (+ total-sessions u1)
                ))
            )
            (map-set mentor-profiles { mentor: mentor }
                (merge profile {
                    rating: updated-rating,
                    total-sessions: (+ total-sessions u1),
                })
            )
            (ok updated-rating)
        )
        (err ERR-MENTOR-NOT-FOUND)
    )
)

;; Public functions
(define-public (register-as-mentor
        (name (string-ascii 100))
        (expertise-areas (list 5 (string-ascii 50)))
        (institution (string-ascii 100))
        (years-experience uint)
        (max-mentees uint)
        (hourly-rate uint)
        (availability-hours uint)
        (bio (string-ascii 300))
        (contact-hash (string-ascii 64))
    )
    (let (
            (mentor-id (+ (var-get mentor-counter) u1))
            (existing-profile (map-get? mentor-profiles { mentor: tx-sender }))
        )
        (asserts! (is-none existing-profile) ERR-ALREADY-REGISTERED)
        (asserts! (> (len name) u0) ERR-INVALID-DATA)
        (asserts! (> max-mentees u0) ERR-INVALID-DATA)
        (asserts! (<= max-mentees u20) ERR-INVALID-DATA)
        (asserts! (> years-experience u0) ERR-INVALID-DATA)

        (map-set mentor-profiles { mentor: tx-sender } {
            mentor-id: mentor-id,
            name: name,
            expertise-areas: expertise-areas,
            institution: institution,
            years-experience: years-experience,
            max-mentees: max-mentees,
            current-mentees: u0,
            hourly-rate: hourly-rate,
            availability-hours: availability-hours,
            bio: bio,
            status: MENTOR-STATUS-AVAILABLE,
            rating: u400, ;; Default 4.0 rating (out of 5.0 * 100)
            total-sessions: u0,
            registered-at: stacks-block-height,
            verified: false,
            contact-hash: contact-hash,
        })

        (var-set mentor-counter mentor-id)
        (ok mentor-id)
    )
)

(define-public (register-student-for-mentorship
        (preferred-areas (list 3 (string-ascii 50)))
        (learning-goals (string-ascii 200))
        (time-commitment uint)
        (budget uint)
        (max-mentors uint)
    )
    (let ((existing-registration (map-get? student-mentorship { student: tx-sender })))
        (asserts! (is-none existing-registration) ERR-ALREADY-REGISTERED)
        (asserts! (> (len learning-goals) u0) ERR-INVALID-DATA)
        (asserts! (> time-commitment u0) ERR-INVALID-DATA)
        (asserts! (<= max-mentors u5) ERR-INVALID-DATA)

        (map-set student-mentorship { student: tx-sender } {
            preferred-areas: preferred-areas,
            learning-goals: learning-goals,
            time-commitment: time-commitment,
            budget: budget,
            active-matches: u0,
            max-mentors: max-mentors,
            registered-at: stacks-block-height,
            total-sessions: u0,
        })

        (ok true)
    )
)

(define-public (create-match-request
        (preferred-area (string-ascii 50))
        (budget uint)
        (urgency uint)
        (description (string-ascii 200))
    )
    (let ((student-profile (unwrap! (map-get? student-mentorship { student: tx-sender })
            ERR-STUDENT-NOT-FOUND
        )))
        (asserts! (> budget u0) ERR-INVALID-DATA)
        (asserts! (<= urgency u3) ERR-INVALID-DATA)
        ;; 1=low, 2=medium, 3=high

        (map-set match-requests {
            student: tx-sender,
            preferred-area: preferred-area,
        } {
            request-id: (+ (var-get match-counter) u1),
            budget: budget,
            urgency: urgency,
            description: description,
            requested-at: stacks-block-height,
            matched: false,
        })

        (ok true)
    )
)

(define-public (create-mentorship-match
        (mentor principal)
        (student principal)
        (subject-area (string-ascii 50))
        (duration-weeks uint)
        (weekly-hours uint)
    )
    (let (
            (match-id (+ (var-get match-counter) u1))
            (mentor-profile (unwrap! (map-get? mentor-profiles { mentor: mentor })
                ERR-MENTOR-NOT-FOUND
            ))
            (student-profile (unwrap! (map-get? student-mentorship { student: student })
                ERR-STUDENT-NOT-FOUND
            ))
            (total-payment (* (* (get hourly-rate mentor-profile) weekly-hours) duration-weeks))
        )
        (asserts!
            (< (get current-mentees mentor-profile)
                (get max-mentees mentor-profile)
            )
            ERR-CAPACITY-EXCEEDED
        )
        (asserts!
            (< (get active-matches student-profile)
                (get max-mentors student-profile)
            )
            ERR-CAPACITY-EXCEEDED
        )
        (asserts! (>= (get budget student-profile) total-payment)
            ERR-INVALID-DATA
        )
        (asserts! (is-eq (get status mentor-profile) MENTOR-STATUS-AVAILABLE)
            ERR-INVALID-STATUS
        )

        ;; Create the match
        (map-set mentorship-matches { match-id: match-id } {
            mentor: mentor,
            student: student,
            subject-area: subject-area,
            start-date: stacks-block-height,
            duration-weeks: duration-weeks,
            status: MATCH-STATUS-PENDING,
            weekly-hours: weekly-hours,
            total-payment: total-payment,
            created-at: stacks-block-height,
            completed-at: none,
        })

        ;; Update counters
        (map-set mentor-profiles { mentor: mentor }
            (merge mentor-profile { current-mentees: (+ (get current-mentees mentor-profile) u1) })
        )

        (map-set student-mentorship { student: student }
            (merge student-profile { active-matches: (+ (get active-matches student-profile) u1) })
        )

        (var-set match-counter match-id)
        (ok match-id)
    )
)

(define-public (schedule-mentoring-session
        (match-id uint)
        (scheduled-at uint)
        (duration-minutes uint)
        (topic (string-ascii 100))
    )
    (let (
            (session-id (+ (var-get session-counter) u1))
            (match-info (unwrap! (map-get? mentorship-matches { match-id: match-id })
                ERR-MATCH-NOT-FOUND
            ))
        )
        (asserts!
            (or (is-eq tx-sender (get mentor match-info)) (is-eq tx-sender (get student match-info)))
            ERR-NOT-AUTHORIZED
        )
        (asserts! (is-eq (get status match-info) MATCH-STATUS-ACTIVE)
            ERR-INVALID-STATUS
        )
        (asserts! (> duration-minutes u0) ERR-INVALID-DATA)
        (asserts! (<= duration-minutes u240) ERR-INVALID-DATA)
        ;; Max 4 hours

        (map-set mentoring-sessions { session-id: session-id } {
            match-id: match-id,
            mentor: (get mentor match-info),
            student: (get student match-info),
            scheduled-at: scheduled-at,
            duration-minutes: duration-minutes,
            topic: topic,
            status: SESSION-STATUS-SCHEDULED,
            notes-hash: none,
            student-rating: none,
            mentor-rating: none,
        })

        (var-set session-counter session-id)
        (ok session-id)
    )
)

(define-public (complete-session
        (session-id uint)
        (notes-hash (string-ascii 64))
    )
    (match (map-get? mentoring-sessions { session-id: session-id })
        session (begin
            (asserts!
                (or (is-eq tx-sender (get mentor session)) (is-eq tx-sender (get student session)))
                ERR-NOT-AUTHORIZED
            )
            (asserts! (is-eq (get status session) SESSION-STATUS-SCHEDULED)
                ERR-INVALID-STATUS
            )

            (map-set mentoring-sessions { session-id: session-id }
                (merge session {
                    status: SESSION-STATUS-COMPLETED,
                    notes-hash: (some notes-hash),
                })
            )

            (ok true)
        )
        ERR-SESSION-NOT-FOUND
    )
)

(define-public (rate-session
        (session-id uint)
        (rating uint)
    )
    (match (map-get? mentoring-sessions { session-id: session-id })
        session (begin
            (asserts!
                (or (is-eq tx-sender (get mentor session)) (is-eq tx-sender (get student session)))
                ERR-NOT-AUTHORIZED
            )
            (asserts! (is-eq (get status session) SESSION-STATUS-COMPLETED)
                ERR-INVALID-STATUS
            )
            (asserts! (is-valid-rating rating) ERR-INVALID-RATING)

            (if (is-eq tx-sender (get student session))
                ;; Student rating the mentor
                (begin
                    (map-set mentoring-sessions { session-id: session-id }
                        (merge session { mentor-rating: (some rating) })
                    )
                    (let ((rating-result (update-mentor-rating (get mentor session) rating)))
                        (ok true)
                    )
                )
                ;; Mentor rating the student (for student's learning progress)
                (begin
                    (map-set mentoring-sessions { session-id: session-id }
                        (merge session { student-rating: (some rating) })
                    )
                    (ok true)
                )
            )
        )
        ERR-SESSION-NOT-FOUND
    )
)

(define-public (activate-match (match-id uint))
    (match (map-get? mentorship-matches { match-id: match-id })
        match-info (begin
            (asserts!
                (or (is-eq tx-sender (get mentor match-info)) (is-eq tx-sender (get student match-info)))
                ERR-NOT-AUTHORIZED
            )
            (asserts! (is-eq (get status match-info) MATCH-STATUS-PENDING)
                ERR-INVALID-STATUS
            )

            (map-set mentorship-matches { match-id: match-id }
                (merge match-info { status: MATCH-STATUS-ACTIVE })
            )

            (ok true)
        )
        ERR-MATCH-NOT-FOUND
    )
)

(define-public (complete-mentorship (match-id uint))
    (match (map-get? mentorship-matches { match-id: match-id })
        match-info (begin
            (asserts!
                (or (is-eq tx-sender (get mentor match-info)) (is-eq tx-sender (get student match-info)))
                ERR-NOT-AUTHORIZED
            )
            (asserts! (is-eq (get status match-info) MATCH-STATUS-ACTIVE)
                ERR-INVALID-STATUS
            )

            ;; Update match status
            (map-set mentorship-matches { match-id: match-id }
                (merge match-info {
                    status: MATCH-STATUS-COMPLETED,
                    completed-at: (some stacks-block-height),
                })
            )

            ;; Update mentor availability
            (match (map-get? mentor-profiles { mentor: (get mentor match-info) })
                mentor-profile (map-set mentor-profiles { mentor: (get mentor match-info) }
                    (merge mentor-profile { current-mentees: (- (get current-mentees mentor-profile) u1) })
                )
                true
            )

            ;; Update student active matches
            (match (map-get? student-mentorship { student: (get student match-info) })
                student-profile (map-set student-mentorship { student: (get student match-info) }
                    (merge student-profile { active-matches: (- (get active-matches student-profile) u1) })
                )
                true
            )

            (ok true)
        )
        ERR-MATCH-NOT-FOUND
    )
)

;; Admin function to verify mentors
(define-public (verify-mentor
        (mentor principal)
        (verified bool)
    )
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)

        (match (map-get? mentor-profiles { mentor: mentor })
            profile (begin
                (map-set mentor-profiles { mentor: mentor }
                    (merge profile { verified: verified })
                )
                (ok verified)
            )
            ERR-MENTOR-NOT-FOUND
        )
    )
)

;; Read-only functions
(define-read-only (get-mentor-profile (mentor principal))
    (map-get? mentor-profiles { mentor: mentor })
)

(define-read-only (get-student-mentorship-info (student principal))
    (map-get? student-mentorship { student: student })
)

(define-read-only (get-match-info (match-id uint))
    (map-get? mentorship-matches { match-id: match-id })
)

(define-read-only (get-session-info (session-id uint))
    (map-get? mentoring-sessions { session-id: session-id })
)

(define-read-only (get-match-request
        (student principal)
        (preferred-area (string-ascii 50))
    )
    (map-get? match-requests {
        student: student,
        preferred-area: preferred-area,
    })
)

(define-read-only (get-mentor-expertise
        (mentor principal)
        (subject (string-ascii 50))
    )
    (map-get? mentor-expertise {
        mentor: mentor,
        subject: subject,
    })
)

(define-read-only (get-counters)
    {
        mentors: (var-get mentor-counter),
        matches: (var-get match-counter),
        sessions: (var-get session-counter),
    }
)

(define-read-only (calculate-match-compatibility
        (mentor principal)
        (student principal)
    )
    (calculate-compatibility-score mentor student)
)

(define-read-only (is-mentor-available (mentor principal))
    (match (map-get? mentor-profiles { mentor: mentor })
        profile (and
            (is-eq (get status profile) MENTOR-STATUS-AVAILABLE)
            (< (get current-mentees profile) (get max-mentees profile))
        )
        false
    )
)

(define-read-only (get-contract-owner)
    (var-get contract-owner)
)
