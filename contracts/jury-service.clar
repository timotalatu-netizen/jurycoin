;; JuryCoin - Jury Service Contract
;; Tokenized jury duty incentives - Service tracking and case management

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_DATA (err u102))
(define-constant ERR_ALREADY_REGISTERED (err u103))
(define-constant ERR_NOT_ELIGIBLE (err u104))
(define-constant ERR_CASE_FULL (err u105))
(define-constant ERR_ALREADY_ASSIGNED (err u106))
(define-constant ERR_CASE_NOT_ACTIVE (err u107))
(define-constant ERR_SERVICE_NOT_COMPLETED (err u108))
(define-constant ERR_INVALID_PERFORMANCE (err u109))
(define-constant ERR_TOO_YOUNG (err u110))

;; Jury duty parameters
(define-constant MIN_AGE u18)
(define-constant MAX_AGE u75)
(define-constant MAX_JURORS_PER_CASE u12)
(define-constant MIN_SERVICE_DAYS u1)
(define-constant MAX_SERVICE_DAYS u365)
(define-constant PERFORMANCE_SCALE u100)

;; Case types and their base rewards
(define-constant CIVIL_BASE_REWARD u50)
(define-constant CRIMINAL_BASE_REWARD u75)
(define-constant COMPLEX_BASE_REWARD u100)
(define-constant FEDERAL_BASE_REWARD u150)
(define-constant GRAND_JURY_BASE_REWARD u200)

;; Data Variables
(define-data-var citizen-counter uint u0)
(define-data-var case-counter uint u0)
(define-data-var service-record-counter uint u0)
(define-data-var court-admin principal CONTRACT_OWNER)
(define-data-var total-citizens uint u0)
(define-data-var total-cases uint u0)

;; Data Maps
;; Citizen registration and information
(define-map citizens
    principal
    {
        citizen: principal,
        name: (string-utf8 100),
        email: (string-utf8 100),
        id-number: (string-ascii 20),
        age: uint,
        registered-at: uint,
        eligible: bool,
        available: bool,
        total-cases-assigned: uint,
        total-cases-completed: uint,
        total-service-days: uint,
        last-service-date: (optional uint),
        exemption-reason: (optional (string-utf8 200))
    }
)

;; Jury cases
(define-map jury-cases
    uint
    {
        case-id: uint,
        case-type: (string-ascii 20),
        case-title: (string-utf8 200),
        required-jurors: uint,
        selected-jurors: (list 12 principal),
        alternate-jurors: (list 4 principal),
        start-date: uint,
        expected-duration: uint,
        actual-duration: (optional uint),
        status: (string-ascii 20),
        complexity-level: uint,
        base-reward: uint,
        created-by: principal,
        completed: bool
    }
)

;; Service records - tracks individual jury service
(define-map service-records
    uint
    {
        record-id: uint,
        citizen: principal,
        case-id: uint,
        role: (string-ascii 20),
        days-served: uint,
        performance-score: uint,
        attendance-rate: uint,
        completion-date: (optional uint),
        verified: bool,
        tokens-earned: uint,
        notes: (string-utf8 300)
    }
)

;; Case assignments - who is assigned to which case
(define-map case-assignments
    {case-id: uint, citizen: principal}
    {
        assigned-at: uint,
        accepted: bool,
        role: (string-ascii 20),
        status: (string-ascii 20)
    }
)

;; Citizen availability tracking
(define-map citizen-availability
    principal
    {
        available: bool,
        available-from: uint,
        available-until: uint,
        max-case-duration: uint,
        preferred-case-types: (list 5 (string-ascii 20)),
        updated-at: uint
    }
)

;; Absence tracking
(define-map absence-records
    {case-id: uint, citizen: principal}
    {
        absence-date: uint,
        reason: (string-utf8 200),
        excused: bool,
        penalty-applied: bool
    }
)

;; Private Functions

;; Check if citizen meets age requirements
(define-private (is-age-eligible (age uint))
    (and (>= age MIN_AGE) (<= age MAX_AGE))
)

;; Get base reward for case type
(define-private (get-base-reward-for-case-type (case-type (string-ascii 20)))
    (if (is-eq case-type "civil")
        CIVIL_BASE_REWARD
        (if (is-eq case-type "criminal")
            CRIMINAL_BASE_REWARD
            (if (is-eq case-type "complex")
                COMPLEX_BASE_REWARD
                (if (is-eq case-type "federal")
                    FEDERAL_BASE_REWARD
                    (if (is-eq case-type "grand-jury")
                        GRAND_JURY_BASE_REWARD
                        CIVIL_BASE_REWARD
                    )
                )
            )
        )
    )
)

;; Calculate total tokens earned for service
(define-private (calculate-service-tokens (case-type (string-ascii 20)) (days-served uint) (performance-score uint))
    (let 
        (
            (base-reward (get-base-reward-for-case-type case-type))
            (daily-reward (* base-reward days-served))
            (performance-bonus (if (> performance-score u90)
                (/ (* daily-reward u15) u100)  ;; 15% bonus for excellent performance
                (if (> performance-score u75)
                    (/ (* daily-reward u10) u100)  ;; 10% bonus for good performance
                    u0
                )
            ))
        )
        (+ daily-reward performance-bonus)
    )
)

;; Update citizen statistics after service completion
(define-private (update-citizen-stats (citizen principal) (days-served uint))
    (let 
        (
            (citizen-data (unwrap! (map-get? citizens citizen) false))
        )
        (map-set citizens citizen
            (merge citizen-data
                {
                    total-cases-completed: (+ (get total-cases-completed citizen-data) u1),
                    total-service-days: (+ (get total-service-days citizen-data) days-served),
                    last-service-date: (some stacks-block-height)
                }
            )
        )
    )
)

;; Public Functions

;; Register citizen for jury duty
(define-public (register-citizen 
    (name (string-utf8 100))
    (email (string-utf8 100))
    (id-number (string-ascii 20))
    (age uint)
)
    (begin
        ;; Validation
        (asserts! (> (len name) u0) ERR_INVALID_DATA)
        (asserts! (> (len email) u0) ERR_INVALID_DATA)
        (asserts! (> (len id-number) u0) ERR_INVALID_DATA)
        (asserts! (is-age-eligible age) ERR_TOO_YOUNG)
        (asserts! (is-none (map-get? citizens tx-sender)) ERR_ALREADY_REGISTERED)
        
        ;; Register citizen
        (map-set citizens tx-sender
            {
                citizen: tx-sender,
                name: name,
                email: email,
                id-number: id-number,
                age: age,
                registered-at: stacks-block-height,
                eligible: true,
                available: true,
                total-cases-assigned: u0,
                total-cases-completed: u0,
                total-service-days: u0,
                last-service-date: none,
                exemption-reason: none
            }
        )
        
        ;; Initialize availability
        (map-set citizen-availability tx-sender
            {
                available: true,
                available-from: stacks-block-height,
                available-until: (+ stacks-block-height u52560), ;; Available for 1 year
                max-case-duration: u30, ;; Max 30 days
                preferred-case-types: (list "civil" "criminal"),
                updated-at: stacks-block-height
            }
        )
        
        ;; Update counters
        (var-set citizen-counter (+ (var-get citizen-counter) u1))
        (var-set total-citizens (+ (var-get total-citizens) u1))
        
        (ok true)
    )
)

;; Update citizen availability status
(define-public (update-availability 
    (available bool)
    (available-until uint)
    (max-case-duration uint)
)
    (let 
        (
            (citizen-data (unwrap! (map-get? citizens tx-sender) ERR_NOT_FOUND))
            (availability-data (unwrap! (map-get? citizen-availability tx-sender) ERR_NOT_FOUND))
        )
        ;; Update citizen availability
        (map-set citizens tx-sender
            (merge citizen-data {available: available})
        )
        
        ;; Update detailed availability
        (map-set citizen-availability tx-sender
            (merge availability-data
                {
                    available: available,
                    available-until: available-until,
                    max-case-duration: max-case-duration,
                    updated-at: stacks-block-height
                }
            )
        )
        
        (ok true)
    )
)

;; Create a new jury case
(define-public (create-case
    (case-type (string-ascii 20))
    (case-title (string-utf8 200))
    (required-jurors uint)
    (expected-duration uint)
    (complexity-level uint)
)
    (let 
        (
            (case-id (+ (var-get case-counter) u1))
            (base-reward (get-base-reward-for-case-type case-type))
        )
        ;; Validation (only court admin can create cases)
        (asserts! (is-eq tx-sender (var-get court-admin)) ERR_UNAUTHORIZED)
        (asserts! (> (len case-title) u0) ERR_INVALID_DATA)
        (asserts! (and (> required-jurors u0) (<= required-jurors MAX_JURORS_PER_CASE)) ERR_INVALID_DATA)
        (asserts! (and (> expected-duration u0) (<= expected-duration MAX_SERVICE_DAYS)) ERR_INVALID_DATA)
        
        ;; Create case
        (map-set jury-cases case-id
            {
                case-id: case-id,
                case-type: case-type,
                case-title: case-title,
                required-jurors: required-jurors,
                selected-jurors: (list),
                alternate-jurors: (list),
                start-date: stacks-block-height,
                expected-duration: expected-duration,
                actual-duration: none,
                status: "jury-selection",
                complexity-level: complexity-level,
                base-reward: base-reward,
                created-by: tx-sender,
                completed: false
            }
        )
        
        ;; Update counters
        (var-set case-counter case-id)
        (var-set total-cases (+ (var-get total-cases) u1))
        
        (ok case-id)
    )
)

;; Accept jury summons for a case
(define-public (accept-jury-summons (case-id uint))
    (let 
        (
            (citizen-data (unwrap! (map-get? citizens tx-sender) ERR_NOT_FOUND))
            (case-data (unwrap! (map-get? jury-cases case-id) ERR_NOT_FOUND))
        )
        ;; Validation
        (asserts! (get eligible citizen-data) ERR_NOT_ELIGIBLE)
        (asserts! (get available citizen-data) ERR_NOT_ELIGIBLE)
        (asserts! (is-eq (get status case-data) "jury-selection") ERR_CASE_NOT_ACTIVE)
        (asserts! (< (len (get selected-jurors case-data)) (get required-jurors case-data)) ERR_CASE_FULL)
        (asserts! (is-none (map-get? case-assignments {case-id: case-id, citizen: tx-sender})) ERR_ALREADY_ASSIGNED)
        
        ;; Create assignment
        (map-set case-assignments {case-id: case-id, citizen: tx-sender}
            {
                assigned-at: stacks-block-height,
                accepted: true,
                role: "juror",
                status: "assigned"
            }
        )
        
        ;; Update citizen stats
        (map-set citizens tx-sender
            (merge citizen-data
                {
                    total-cases-assigned: (+ (get total-cases-assigned citizen-data) u1),
                    available: false
                }
            )
        )
        
        ;; Add to case jurors list
        (let 
            (
                (updated-jurors (unwrap! (as-max-len? (append (get selected-jurors case-data) tx-sender) u12) ERR_CASE_FULL))
            )
            (map-set jury-cases case-id
                (merge case-data {selected-jurors: updated-jurors})
            )
        )
        
        (ok true)
    )
)

;; Complete jury service
(define-public (complete-service
    (case-id uint)
    (days-served uint)
    (performance-score uint)
    (notes (string-utf8 300))
)
    (let 
        (
            (citizen-data (unwrap! (map-get? citizens tx-sender) ERR_NOT_FOUND))
            (case-data (unwrap! (map-get? jury-cases case-id) ERR_NOT_FOUND))
            (assignment (unwrap! (map-get? case-assignments {case-id: case-id, citizen: tx-sender}) ERR_NOT_FOUND))
            (record-id (+ (var-get service-record-counter) u1))
            (tokens-earned (calculate-service-tokens (get case-type case-data) days-served performance-score))
        )
        ;; Validation
        (asserts! (get accepted assignment) ERR_NOT_FOUND)
        (asserts! (and (>= days-served MIN_SERVICE_DAYS) (<= days-served MAX_SERVICE_DAYS)) ERR_INVALID_DATA)
        (asserts! (<= performance-score PERFORMANCE_SCALE) ERR_INVALID_PERFORMANCE)
        
        ;; Create service record
        (map-set service-records record-id
            {
                record-id: record-id,
                citizen: tx-sender,
                case-id: case-id,
                role: (get role assignment),
                days-served: days-served,
                performance-score: performance-score,
                attendance-rate: u100, ;; Simplified - assume perfect attendance
                completion-date: (some stacks-block-height),
                verified: false, ;; Needs court verification
                tokens-earned: tokens-earned,
                notes: notes
            }
        )
        
        ;; Update assignment status
        (map-set case-assignments {case-id: case-id, citizen: tx-sender}
            (merge assignment {status: "completed"})
        )
        
        ;; Update citizen statistics
        (update-citizen-stats tx-sender days-served)
        
        ;; Make citizen available again
        (map-set citizens tx-sender
            (merge citizen-data {available: true})
        )
        
        ;; Update counter
        (var-set service-record-counter record-id)
        
        (ok record-id)
    )
)

;; Verify service completion (court admin only)
(define-public (verify-service (record-id uint))
    (let 
        (
            (service-record (unwrap! (map-get? service-records record-id) ERR_NOT_FOUND))
        )
        ;; Only court admin can verify
        (asserts! (is-eq tx-sender (var-get court-admin)) ERR_UNAUTHORIZED)
        
        ;; Mark as verified
        (map-set service-records record-id
            (merge service-record {verified: true})
        )
        
        (ok true)
    )
)

;; Report absence from jury duty
(define-public (report-absence
    (case-id uint)
    (reason (string-utf8 200))
)
    (let 
        (
            (assignment (unwrap! (map-get? case-assignments {case-id: case-id, citizen: tx-sender}) ERR_NOT_FOUND))
        )
        ;; Record absence
        (map-set absence-records {case-id: case-id, citizen: tx-sender}
            {
                absence-date: stacks-block-height,
                reason: reason,
                excused: false, ;; Needs court approval
                penalty-applied: false
            }
        )
        
        (ok true)
    )
)

;; Read-only Functions

;; Get citizen registration details
(define-read-only (get-citizen (citizen principal))
    (map-get? citizens citizen)
)

;; Get jury case information
(define-read-only (get-case (case-id uint))
    (map-get? jury-cases case-id)
)

;; Get service record
(define-read-only (get-service-record (record-id uint))
    (map-get? service-records record-id)
)

;; Get case assignment
(define-read-only (get-case-assignment (case-id uint) (citizen principal))
    (map-get? case-assignments {case-id: case-id, citizen: citizen})
)

;; Check citizen eligibility
(define-read-only (check-eligibility (citizen principal))
    (match (map-get? citizens citizen)
        citizen-data 
            {
                registered: true,
                eligible: (get eligible citizen-data),
                available: (get available citizen-data),
                age-compliant: (is-age-eligible (get age citizen-data))
            }
        {registered: false, eligible: false, available: false, age-compliant: false}
    )
)

;; Get citizen availability
(define-read-only (get-citizen-availability (citizen principal))
    (map-get? citizen-availability citizen)
)

;; Get available citizens for jury duty
(define-read-only (get-available-citizens-count)
    ;; Simplified version - in real implementation would filter and return list
    (var-get total-citizens)
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-citizens: (var-get total-citizens),
        total-cases: (var-get total-cases),
        total-service-records: (var-get service-record-counter)
    }
)

;; Get citizen's service history
(define-read-only (get-citizen-service-history (citizen principal))
    ;; Simplified version - returns basic stats
    (match (map-get? citizens citizen)
        citizen-data
            {
                total-cases-assigned: (get total-cases-assigned citizen-data),
                total-cases-completed: (get total-cases-completed citizen-data),
                total-service-days: (get total-service-days citizen-data),
                last-service-date: (get last-service-date citizen-data)
            }
        {total-cases-assigned: u0, total-cases-completed: u0, total-service-days: u0, last-service-date: none}
    )
)

;; title: jury-service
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

