;; Scholarship Application Platform - Matcher Contract
;; Centralized system for matching students with scholarships, verifying eligibility,
;; managing applications, tracking disbursements, and monitoring academic progress

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-not-eligible (err u105))
(define-constant err-already-applied (err u106))
(define-constant err-invalid-status (err u107))
(define-constant err-scholarship-full (err u108))
(define-constant err-deadline-passed (err u109))

;; Data Variables
(define-data-var scholarship-nonce uint u0)
(define-data-var application-nonce uint u0)
(define-data-var disbursement-nonce uint u0)

;; Data Maps

;; Scholarship registry
(define-map scholarships
  { scholarship-id: uint }
  {
    name: (string-utf8 200),
    provider: principal,
    award-amount: uint,
    duration-months: uint,
    min-gpa: uint,
    field-of-study: (string-utf8 100),
    year-level: uint,
    available-slots: uint,
    filled-slots: uint,
    deadline: uint,
    is-active: bool,
    is-renewable: bool,
    created-at: uint
  }
)

;; Student profiles
(define-map students
  { student: principal }
  {
    gpa: uint,
    field-of-study: (string-utf8 100),
    year-level: uint,
    enrollment-status: (string-ascii 20),
    financial-need: bool,
    registered-at: uint,
    is-verified: bool
  }
)

;; Applications
(define-map applications
  { application-id: uint }
  {
    scholarship-id: uint,
    student: principal,
    submitted-at: uint,
    status: (string-ascii 20),
    reviewed-by: (optional principal),
    reviewed-at: (optional uint),
    rejection-reason: (optional (string-utf8 500)),
    award-amount: uint
  }
)

;; Student application tracking (prevent duplicates)
(define-map student-scholarship-applications
  { student: principal, scholarship-id: uint }
  { application-id: uint, status: (string-ascii 20) }
)

;; Disbursements
(define-map disbursements
  { disbursement-id: uint }
  {
    application-id: uint,
    student: principal,
    amount: uint,
    disbursed-at: uint,
    disbursed-by: principal,
    semester: uint,
    academic-year: uint,
    is-renewal: bool
  }
)

;; Academic progress tracking for renewals
(define-map academic-progress
  { student: principal, academic-year: uint, semester: uint }
  {
    gpa: uint,
    credits-completed: uint,
    is-satisfactory: bool,
    verified-at: uint,
    verified-by: principal
  }
)

;; Application count per scholarship
(define-map scholarship-application-count
  { scholarship-id: uint }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-scholarship (scholarship-id uint))
  (map-get? scholarships { scholarship-id: scholarship-id })
)

(define-read-only (get-student-profile (student principal))
  (map-get? students { student: student })
)

(define-read-only (get-application (application-id uint))
  (map-get? applications { application-id: application-id })
)

(define-read-only (get-disbursement (disbursement-id uint))
  (map-get? disbursements { disbursement-id: disbursement-id })
)

(define-read-only (get-academic-progress (student principal) (academic-year uint) (semester uint))
  (map-get? academic-progress { student: student, academic-year: academic-year, semester: semester })
)

(define-read-only (get-student-application-status (student principal) (scholarship-id uint))
  (map-get? student-scholarship-applications { student: student, scholarship-id: scholarship-id })
)

(define-read-only (get-scholarship-count)
  (var-get scholarship-nonce)
)

(define-read-only (get-application-count)
  (var-get application-nonce)
)

(define-read-only (check-eligibility (student principal) (scholarship-id uint))
  (let
    (
      (student-data (unwrap! (map-get? students { student: student }) err-not-found))
      (scholarship-data (unwrap! (map-get? scholarships { scholarship-id: scholarship-id }) err-not-found))
    )
    (ok {
      gpa-eligible: (>= (get gpa student-data) (get min-gpa scholarship-data)),
      field-match: (is-eq (get field-of-study student-data) (get field-of-study scholarship-data)),
      year-eligible: (>= (get year-level student-data) (get year-level scholarship-data)),
      slots-available: (< (get filled-slots scholarship-data) (get available-slots scholarship-data)),
      deadline-ok: (< block-height (get deadline scholarship-data)),
      is-verified: (get is-verified student-data)
    })
  )
)

;; Public functions

;; Create a new scholarship
(define-public (create-scholarship
  (name (string-utf8 200))
  (award-amount uint)
  (duration-months uint)
  (min-gpa uint)
  (field-of-study (string-utf8 100))
  (year-level uint)
  (available-slots uint)
  (deadline uint)
  (is-renewable bool)
)
  (let
    (
      (scholarship-id (var-get scholarship-nonce))
    )
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> award-amount u0) err-invalid-input)
    (asserts! (> available-slots u0) err-invalid-input)
    (asserts! (> deadline block-height) err-invalid-input)
    (asserts! (<= min-gpa u4000) err-invalid-input)
    
    (map-set scholarships
      { scholarship-id: scholarship-id }
      {
        name: name,
        provider: tx-sender,
        award-amount: award-amount,
        duration-months: duration-months,
        min-gpa: min-gpa,
        field-of-study: field-of-study,
        year-level: year-level,
        available-slots: available-slots,
        filled-slots: u0,
        deadline: deadline,
        is-active: true,
        is-renewable: is-renewable,
        created-at: block-height
      }
    )
    
    (var-set scholarship-nonce (+ scholarship-id u1))
    (ok scholarship-id)
  )
)

;; Register student profile
(define-public (register-student
  (gpa uint)
  (field-of-study (string-utf8 100))
  (year-level uint)
  (enrollment-status (string-ascii 20))
  (financial-need bool)
)
  (let
    (
      (existing-student (map-get? students { student: tx-sender }))
    )
    (asserts! (is-none existing-student) err-already-exists)
    (asserts! (<= gpa u4000) err-invalid-input)
    (asserts! (> (len field-of-study) u0) err-invalid-input)
    (asserts! (and (>= year-level u1) (<= year-level u4)) err-invalid-input)
    
    (ok (map-set students
      { student: tx-sender }
      {
        gpa: gpa,
        field-of-study: field-of-study,
        year-level: year-level,
        enrollment-status: enrollment-status,
        financial-need: financial-need,
        registered-at: block-height,
        is-verified: false
      }
    ))
  )
)

;; Update student profile
(define-public (update-student-profile
  (gpa uint)
  (year-level uint)
  (enrollment-status (string-ascii 20))
)
  (let
    (
      (student-data (unwrap! (map-get? students { student: tx-sender }) err-not-found))
    )
    (asserts! (<= gpa u4000) err-invalid-input)
    (asserts! (and (>= year-level u1) (<= year-level u4)) err-invalid-input)
    
    (ok (map-set students
      { student: tx-sender }
      (merge student-data {
        gpa: gpa,
        year-level: year-level,
        enrollment-status: enrollment-status
      })
    ))
  )
)

;; Submit scholarship application
(define-public (submit-application (scholarship-id uint))
  (let
    (
      (student-data (unwrap! (map-get? students { student: tx-sender }) err-not-found))
      (scholarship-data (unwrap! (map-get? scholarships { scholarship-id: scholarship-id }) err-not-found))
      (application-id (var-get application-nonce))
      (existing-app (map-get? student-scholarship-applications { student: tx-sender, scholarship-id: scholarship-id }))
    )
    ;; Validations
    (asserts! (is-none existing-app) err-already-applied)
    (asserts! (get is-active scholarship-data) err-invalid-status)
    (asserts! (< block-height (get deadline scholarship-data)) err-deadline-passed)
    (asserts! (< (get filled-slots scholarship-data) (get available-slots scholarship-data)) err-scholarship-full)
    (asserts! (get is-verified student-data) err-not-eligible)
    
    ;; Check eligibility
    (asserts! (>= (get gpa student-data) (get min-gpa scholarship-data)) err-not-eligible)
    (asserts! (is-eq (get field-of-study student-data) (get field-of-study scholarship-data)) err-not-eligible)
    (asserts! (>= (get year-level student-data) (get year-level scholarship-data)) err-not-eligible)
    
    ;; Create application
    (map-set applications
      { application-id: application-id }
      {
        scholarship-id: scholarship-id,
        student: tx-sender,
        submitted-at: block-height,
        status: "pending",
        reviewed-by: none,
        reviewed-at: none,
        rejection-reason: none,
        award-amount: u0
      }
    )
    
    ;; Track student application
    (map-set student-scholarship-applications
      { student: tx-sender, scholarship-id: scholarship-id }
      { application-id: application-id, status: "pending" }
    )
    
    (var-set application-nonce (+ application-id u1))
    (ok application-id)
  )
)

;; Approve application (by scholarship provider)
(define-public (approve-application (application-id uint) (award-amount uint))
  (let
    (
      (application (unwrap! (map-get? applications { application-id: application-id }) err-not-found))
      (scholarship-data (unwrap! (map-get? scholarships { scholarship-id: (get scholarship-id application) }) err-not-found))
    )
    (asserts! (is-eq (get provider scholarship-data) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status application) "pending") err-invalid-status)
    (asserts! (<= award-amount (get award-amount scholarship-data)) err-invalid-input)
    (asserts! (< (get filled-slots scholarship-data) (get available-slots scholarship-data)) err-scholarship-full)
    
    ;; Update application
    (map-set applications
      { application-id: application-id }
      (merge application {
        status: "approved",
        reviewed-by: (some tx-sender),
        reviewed-at: (some block-height),
        award-amount: award-amount
      })
    )
    
    ;; Update student application status
    (map-set student-scholarship-applications
      { student: (get student application), scholarship-id: (get scholarship-id application) }
      { application-id: application-id, status: "approved" }
    )
    
    ;; Update scholarship filled slots
    (map-set scholarships
      { scholarship-id: (get scholarship-id application) }
      (merge scholarship-data {
        filled-slots: (+ (get filled-slots scholarship-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Reject application
(define-public (reject-application (application-id uint) (reason (string-utf8 500)))
  (let
    (
      (application (unwrap! (map-get? applications { application-id: application-id }) err-not-found))
      (scholarship-data (unwrap! (map-get? scholarships { scholarship-id: (get scholarship-id application) }) err-not-found))
    )
    (asserts! (is-eq (get provider scholarship-data) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status application) "pending") err-invalid-status)
    
    ;; Update application
    (map-set applications
      { application-id: application-id }
      (merge application {
        status: "rejected",
        reviewed-by: (some tx-sender),
        reviewed-at: (some block-height),
        rejection-reason: (some reason)
      })
    )
    
    ;; Update student application status
    (map-set student-scholarship-applications
      { student: (get student application), scholarship-id: (get scholarship-id application) }
      { application-id: application-id, status: "rejected" }
    )
    
    (ok true)
  )
)

;; Record disbursement
(define-public (record-disbursement
  (application-id uint)
  (amount uint)
  (semester uint)
  (academic-year uint)
  (is-renewal bool)
)
  (let
    (
      (application (unwrap! (map-get? applications { application-id: application-id }) err-not-found))
      (scholarship-data (unwrap! (map-get? scholarships { scholarship-id: (get scholarship-id application) }) err-not-found))
      (disbursement-id (var-get disbursement-nonce))
    )
    (asserts! (is-eq (get provider scholarship-data) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status application) "approved") err-invalid-status)
    (asserts! (<= amount (get award-amount application)) err-invalid-input)
    
    (map-set disbursements
      { disbursement-id: disbursement-id }
      {
        application-id: application-id,
        student: (get student application),
        amount: amount,
        disbursed-at: block-height,
        disbursed-by: tx-sender,
        semester: semester,
        academic-year: academic-year,
        is-renewal: is-renewal
      }
    )
    
    (var-set disbursement-nonce (+ disbursement-id u1))
    (ok disbursement-id)
  )
)

;; Record academic progress (for renewals)
(define-public (record-academic-progress
  (student principal)
  (academic-year uint)
  (semester uint)
  (gpa uint)
  (credits-completed uint)
  (is-satisfactory bool)
)
  (let
    (
      (student-data (unwrap! (map-get? students { student: student }) err-not-found))
    )
    (asserts! (<= gpa u4000) err-invalid-input)
    
    (ok (map-set academic-progress
      { student: student, academic-year: academic-year, semester: semester }
      {
        gpa: gpa,
        credits-completed: credits-completed,
        is-satisfactory: is-satisfactory,
        verified-at: block-height,
        verified-by: tx-sender
      }
    ))
  )
)

;; Verify student (by authorized verifier)
(define-public (verify-student (student principal))
  (let
    (
      (student-data (unwrap! (map-get? students { student: student }) err-not-found))
    )
    (ok (map-set students
      { student: student }
      (merge student-data { is-verified: true })
    ))
  )
)

;; Deactivate scholarship
(define-public (deactivate-scholarship (scholarship-id uint))
  (let
    (
      (scholarship-data (unwrap! (map-get? scholarships { scholarship-id: scholarship-id }) err-not-found))
    )
    (asserts! (is-eq (get provider scholarship-data) tx-sender) err-unauthorized)
    
    (ok (map-set scholarships
      { scholarship-id: scholarship-id }
      (merge scholarship-data { is-active: false })
    ))
  )
)


;; title: scholarship-matcher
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

