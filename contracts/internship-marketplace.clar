;; InternNet - Verified Internship Marketplace Smart Contract
;; A decentralized platform for verified internship completion certificates
;; Built on Stacks blockchain for secure, transparent internship verification

;; ===========================================
;; CONSTANTS AND ERROR CODES
;; ===========================================

;; Error codes for various failure scenarios
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INSUFFICIENT_STAKE (err u103))
(define-constant ERR_INVALID_DURATION (err u104))
(define-constant ERR_APPLICATION_CLOSED (err u105))
(define-constant ERR_ALREADY_APPLIED (err u106))
(define-constant ERR_NOT_SELECTED (err u107))
(define-constant ERR_ALREADY_COMPLETED (err u108))
(define-constant ERR_CERTIFICATE_EXISTS (err u109))
(define-constant ERR_INVALID_COMPANY (err u110))

;; Minimum stake amounts and operational parameters
(define-constant MIN_COMPANY_STAKE u1000000) ;; 1 STX minimum stake
(define-constant MIN_INTERNSHIP_DURATION u30) ;; 30 days minimum
(define-constant MAX_INTERNSHIP_DURATION u365) ;; 365 days maximum
(define-constant PLATFORM_FEE_RATE u50) ;; 0.5% platform fee (50 basis points)

;; Contract owner for administrative functions
(define-constant CONTRACT_OWNER tx-sender)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Global counters for unique IDs
(define-data-var company-id-counter uint u0)
(define-data-var internship-id-counter uint u0)
(define-data-var application-id-counter uint u0)
(define-data-var certificate-id-counter uint u0)

;; Platform statistics and metrics
(define-data-var total-companies uint u0)
(define-data-var total-internships uint u0)
(define-data-var total-applications uint u0)
(define-data-var total-completions uint u0)
(define-data-var platform-revenue uint u0)

;; ===========================================
;; DATA STRUCTURES AND MAPS
;; ===========================================

;; Company profile structure with verification and reputation data
(define-map companies uint {
  owner: principal,
  name: (string-ascii 100),
  description: (string-ascii 500),
  website: (string-ascii 200),
  stake-amount: uint,
  reputation-score: uint,
  total-internships: uint,
  completed-internships: uint,
  verified: bool,
  created-at: uint
})

;; Internship opportunity structure with comprehensive details
(define-map internships uint {
  company-id: uint,
  title: (string-ascii 100),
  description: (string-ascii 1000),
  requirements: (string-ascii 500),
  duration-days: uint,
  compensation: uint,
  max-applicants: uint,
  current-applicants: uint,
  selected-intern: (optional principal),
  status: (string-ascii 20), ;; "open", "filled", "completed", "disputed"
  created-at: uint,
  application-deadline: uint
})

;; Application tracking for intern applications to internships
(define-map applications uint {
  internship-id: uint,
  applicant: principal,
  cover-letter: (string-ascii 1000),
  qualifications: (string-ascii 500),
  status: (string-ascii 20), ;; "pending", "selected", "rejected"
  applied-at: uint
})

;; Completion certificates as verifiable proof of internship completion
(define-map completion-certificates uint {
  internship-id: uint,
  intern: principal,
  company-id: uint,
  completion-date: uint,
  performance-rating: uint, ;; 1-10 scale
  skills-gained: (string-ascii 500),
  certificate-uri: (string-ascii 200),
  verified-by: principal,
  is-tradeable: bool
})

;; User application history for preventing duplicate applications
(define-map user-applications {user: principal, internship: uint} uint)

;; Company ownership mapping for authorization checks
(define-map company-owners principal uint)

;; Certificate ownership for transfer functionality
(define-map certificate-owners uint principal)

;; ===========================================
;; PUBLIC COMPANY FUNCTIONS
;; ===========================================

;; Register a new company with stake requirement
(define-public (register-company (name (string-ascii 100)) 
                                (description (string-ascii 500))
                                (website (string-ascii 200))
                                (stake-amount uint))
  (let ((company-id (+ (var-get company-id-counter) u1))
        (caller tx-sender))
    (asserts! (>= stake-amount MIN_COMPANY_STAKE) ERR_INSUFFICIENT_STAKE)
    (asserts! (is-none (map-get? company-owners caller)) ERR_ALREADY_EXISTS)
    
    ;; Transfer stake to contract
    (try! (stx-transfer? stake-amount caller (as-contract tx-sender)))
    
    ;; Create company profile
    (map-set companies company-id {
      owner: caller,
      name: name,
      description: description,
      website: website,
      stake-amount: stake-amount,
      reputation-score: u5, ;; Starting reputation
      total-internships: u0,
      completed-internships: u0,
      verified: false,
      created-at: stacks-block-height
    })
    
    ;; Update mappings and counters
    (map-set company-owners caller company-id)
    (var-set company-id-counter company-id)
    (var-set total-companies (+ (var-get total-companies) u1))
    
    (ok company-id)))

;; Post a new internship opportunity
(define-public (post-internship (title (string-ascii 100))
                               (description (string-ascii 1000))
                               (requirements (string-ascii 500))
                               (duration-days uint)
                               (compensation uint)
                               (max-applicants uint)
                               (application-deadline uint))
  (let ((internship-id (+ (var-get internship-id-counter) u1))
        (caller tx-sender)
        (company-id (unwrap! (map-get? company-owners caller) ERR_UNAUTHORIZED)))
    
    ;; Validate parameters
    (asserts! (and (>= duration-days MIN_INTERNSHIP_DURATION)
                   (<= duration-days MAX_INTERNSHIP_DURATION)) ERR_INVALID_DURATION)
    (asserts! (> application-deadline stacks-block-height) ERR_INVALID_DURATION)
    
    ;; Create internship posting
    (map-set internships internship-id {
      company-id: company-id,
      title: title,
      description: description,
      requirements: requirements,
      duration-days: duration-days,
      compensation: compensation,
      max-applicants: max-applicants,
      current-applicants: u0,
      selected-intern: none,
      status: "open",
      created-at: stacks-block-height,
      application-deadline: application-deadline
    })
    
    ;; Update counters and company stats
    (var-set internship-id-counter internship-id)
    (var-set total-internships (+ (var-get total-internships) u1))
    
    ;; Update company internship count
    (match (map-get? companies company-id)
      company-data
      (map-set companies company-id 
        (merge company-data {total-internships: (+ (get total-internships company-data) u1)}))
      false)
    
    (ok internship-id)))

;; Select an intern for an internship position
(define-public (select-intern (internship-id uint) (intern-principal principal))
  (let ((caller tx-sender)
        (internship-data (unwrap! (map-get? internships internship-id) ERR_NOT_FOUND))
        (company-id (get company-id internship-data)))
    
    ;; Verify caller owns the company
    (asserts! (is-eq (unwrap! (map-get? company-owners caller) ERR_UNAUTHORIZED) company-id) ERR_UNAUTHORIZED)
    ;; Verify internship is still open
    (asserts! (is-eq (get status internship-data) "open") ERR_APPLICATION_CLOSED)
    ;; Verify no intern selected yet
    (asserts! (is-none (get selected-intern internship-data)) ERR_ALREADY_EXISTS)
    
    ;; Update internship with selected intern
    (map-set internships internship-id 
      (merge internship-data {
        selected-intern: (some intern-principal),
        status: "filled"
      }))
    
    (ok true)))

;; Verify internship completion and issue certificate
(define-public (verify-completion (internship-id uint)
                                 (performance-rating uint)
                                 (skills-gained (string-ascii 500))
                                 (certificate-uri (string-ascii 200)))
  (let ((caller tx-sender)
        (certificate-id (+ (var-get certificate-id-counter) u1))
        (internship-data (unwrap! (map-get? internships internship-id) ERR_NOT_FOUND))
        (company-id (get company-id internship-data))
        (intern (unwrap! (get selected-intern internship-data) ERR_NOT_SELECTED)))
    
    ;; Verify caller owns the company
    (asserts! (is-eq (unwrap! (map-get? company-owners caller) ERR_UNAUTHORIZED) company-id) ERR_UNAUTHORIZED)
    ;; Verify internship is in filled status
    (asserts! (is-eq (get status internship-data) "filled") ERR_NOT_SELECTED)
    ;; Verify rating is valid (1-10)
    (asserts! (and (>= performance-rating u1) (<= performance-rating u10)) ERR_INVALID_DURATION)
    
    ;; Create completion certificate
    (map-set completion-certificates certificate-id {
      internship-id: internship-id,
      intern: intern,
      company-id: company-id,
      completion-date: stacks-block-height,
      performance-rating: performance-rating,
      skills-gained: skills-gained,
      certificate-uri: certificate-uri,
      verified-by: caller,
      is-tradeable: true
    })
    
    ;; Set certificate ownership
    (map-set certificate-owners certificate-id intern)
    
    ;; Update internship status
    (map-set internships internship-id 
      (merge internship-data {status: "completed"}))
    
    ;; Update counters and company stats
    (var-set certificate-id-counter certificate-id)
    (var-set total-completions (+ (var-get total-completions) u1))
    
    ;; Update company completion count
    (match (map-get? companies company-id)
      company-data
      (map-set companies company-id 
        (merge company-data {completed-internships: (+ (get completed-internships company-data) u1)}))
      false)
    
    (ok certificate-id)))

;; ===========================================
;; PUBLIC INTERN FUNCTIONS
;; ===========================================

;; Apply for an internship position
(define-public (apply-internship (internship-id uint)
                                (cover-letter (string-ascii 1000))
                                (qualifications (string-ascii 500)))
  (let ((application-id (+ (var-get application-id-counter) u1))
        (caller tx-sender)
        (internship-data (unwrap! (map-get? internships internship-id) ERR_NOT_FOUND)))
    
    ;; Verify internship is open and accepting applications
    (asserts! (is-eq (get status internship-data) "open") ERR_APPLICATION_CLOSED)
    (asserts! (< stacks-block-height (get application-deadline internship-data)) ERR_APPLICATION_CLOSED)
    (asserts! (< (get current-applicants internship-data) (get max-applicants internship-data)) ERR_APPLICATION_CLOSED)
    
    ;; Verify user hasn't already applied
    (asserts! (is-none (map-get? user-applications {user: caller, internship: internship-id})) ERR_ALREADY_APPLIED)
    
    ;; Create application record
    (map-set applications application-id {
      internship-id: internship-id,
      applicant: caller,
      cover-letter: cover-letter,
      qualifications: qualifications,
      status: "pending",
      applied-at: stacks-block-height
    })
    
    ;; Track user application to prevent duplicates
    (map-set user-applications {user: caller, internship: internship-id} application-id)
    
    ;; Update internship applicant count
    (map-set internships internship-id 
      (merge internship-data 
        {current-applicants: (+ (get current-applicants internship-data) u1)}))
    
    ;; Update global counters
    (var-set application-id-counter application-id)
    (var-set total-applications (+ (var-get total-applications) u1))
    
    (ok application-id)))

;; Transfer completion certificate to another user
(define-public (transfer-certificate (certificate-id uint) (recipient principal))
  (let ((caller tx-sender)
        (current-owner (unwrap! (map-get? certificate-owners certificate-id) ERR_NOT_FOUND))
        (certificate-data (unwrap! (map-get? completion-certificates certificate-id) ERR_NOT_FOUND)))
    
    ;; Verify caller owns the certificate
    (asserts! (is-eq caller current-owner) ERR_UNAUTHORIZED)
    ;; Verify certificate is tradeable
    (asserts! (get is-tradeable certificate-data) ERR_UNAUTHORIZED)
    
    ;; Transfer ownership
    (map-set certificate-owners certificate-id recipient)
    
    (ok true)))

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get company information by ID
(define-read-only (get-company (company-id uint))
  (map-get? companies company-id))

;; Get internship details by ID
(define-read-only (get-internship (internship-id uint))
  (map-get? internships internship-id))

;; Get application details by ID
(define-read-only (get-application (application-id uint))
  (map-get? applications application-id))

;; Get completion certificate by ID
(define-read-only (get-certificate (certificate-id uint))
  (map-get? completion-certificates certificate-id))

;; Get company ID owned by a principal
(define-read-only (get-company-by-owner (owner principal))
  (map-get? company-owners owner))

;; Get certificate owner
(define-read-only (get-certificate-owner (certificate-id uint))
  (map-get? certificate-owners certificate-id))

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-companies: (var-get total-companies),
    total-internships: (var-get total-internships),
    total-applications: (var-get total-applications),
    total-completions: (var-get total-completions),
    platform-revenue: (var-get platform-revenue)
  })

;; Get current counter values for unique ID generation
(define-read-only (get-counters)
  {
    company-counter: (var-get company-id-counter),
    internship-counter: (var-get internship-id-counter),
    application-counter: (var-get application-id-counter),
    certificate-counter: (var-get certificate-id-counter)
  })

;; Check if user has already applied to an internship
(define-read-only (has-applied (user principal) (internship-id uint))
  (is-some (map-get? user-applications {user: user, internship: internship-id})))
