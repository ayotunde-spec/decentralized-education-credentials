;; title: skill-network
;; version: 1.0.0
;; summary: Peer-to-peer learning and skill verification network
;; description: Facilitates skill sharing and mentorship programs with reputation tracking,
;; processes payments for tutoring services, and validates learning outcomes through community assessment

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-SKILL-NOT-FOUND (err u201))
(define-constant ERR-INSUFFICIENT-FUNDS (err u202))
(define-constant ERR-INVALID-RATING (err u203))
(define-constant ERR-SERVICE-NOT-FOUND (err u204))
(define-constant ERR-ALREADY-ASSESSED (err u205))
(define-constant ERR-INVALID-DURATION (err u206))
(define-constant ERR-SESSION-COMPLETED (err u207))

;; Data variables
(define-data-var skill-id-counter uint u0)
(define-data-var service-id-counter uint u0)
(define-data-var assessment-id-counter uint u0)

;; Skill definitions and micro-credentials
(define-map skills
    { skill-id: uint }
    {
        name: (string-ascii 100),
        category: (string-ascii 50),
        description: (string-ascii 200),
        creator: principal,
        verification-criteria: (string-ascii 300),
        is-active: bool,
        created-at: uint
    }
)

;; User skill proficiency and endorsements
(define-map user-skills
    { user: principal, skill-id: uint }
    {
        proficiency-level: uint, ;; 1-5 scale
        endorsement-count: uint,
        self-assessed: bool,
        verified-by-community: bool,
        last-updated: uint
    }
)

;; Tutoring and mentorship services
(define-map tutoring-services
    { service-id: uint }
    {
        tutor: principal,
        skill-id: uint,
        hourly-rate: uint, ;; in micro-STX
        availability: (string-ascii 100),
        description: (string-ascii 300),
        rating: uint, ;; Average rating * 100
        sessions-completed: uint,
        is-active: bool
    }
)

;; Learning sessions and payments
(define-map learning-sessions
    { session-id: uint }
    {
        tutor: principal,
        learner: principal,
        service-id: uint,
        duration-hours: uint,
        total-cost: uint,
        status: (string-ascii 20), ;; pending, completed, cancelled
        scheduled-time: uint,
        completion-time: (optional uint),
        learner-rating: (optional uint),
        tutor-rating: (optional uint)
    }
)

;; Community assessments for skill validation
(define-map skill-assessments
    { assessment-id: uint }
    {
        assessor: principal,
        assessed-user: principal,
        skill-id: uint,
        score: uint, ;; 1-100
        evidence-hash: (string-ascii 64),
        feedback: (string-ascii 200),
        assessment-date: uint,
        weight: uint ;; Assessor reputation weight
    }
)

;; User reputation system
(define-map user-reputation
    { user: principal }
    {
        teaching-score: uint,
        learning-score: uint,
        assessment-score: uint,
        total-sessions: uint,
        total-earnings: uint,
        total-assessments: uint,
        join-date: uint
    }
)

;; Skill endorsements
(define-map skill-endorsements
    { endorser: principal, endorsed-user: principal, skill-id: uint }
    {
        endorsement-strength: uint, ;; 1-5
        endorsement-date: uint,
        evidence-description: (string-ascii 150)
    }
)

;; Public functions

;; Create a new skill category
(define-public (create-skill 
    (name (string-ascii 100))
    (category (string-ascii 50))
    (description (string-ascii 200))
    (verification-criteria (string-ascii 300))
    )
    (let
        (
            (skill-id (+ (var-get skill-id-counter) u1))
        )
        (map-set skills
            { skill-id: skill-id }
            {
                name: name,
                category: category,
                description: description,
                creator: tx-sender,
                verification-criteria: verification-criteria,
                is-active: true,
                created-at: stacks-block-height
            }
        )
        (var-set skill-id-counter skill-id)
        (ok skill-id)
    )
)

;; Self-assess skill proficiency
(define-public (self-assess-skill (skill-id uint) (proficiency-level uint))
    (begin
        (asserts! (and (>= proficiency-level u1) (<= proficiency-level u5)) ERR-INVALID-RATING)
        (asserts! (is-some (map-get? skills { skill-id: skill-id })) ERR-SKILL-NOT-FOUND)
        
        (map-set user-skills
            { user: tx-sender, skill-id: skill-id }
            {
                proficiency-level: proficiency-level,
                endorsement-count: u0,
                self-assessed: true,
                verified-by-community: false,
                last-updated: stacks-block-height
            }
        )
        (ok true)
    )
)

;; Endorse another user's skill
(define-public (endorse-skill 
    (endorsed-user principal)
    (skill-id uint)
    (endorsement-strength uint)
    (evidence-description (string-ascii 150))
    )
    (begin
        (asserts! (and (>= endorsement-strength u1) (<= endorsement-strength u5)) ERR-INVALID-RATING)
        (asserts! (is-some (map-get? skills { skill-id: skill-id })) ERR-SKILL-NOT-FOUND)
        (asserts! (not (is-eq tx-sender endorsed-user)) ERR-NOT-AUTHORIZED)
        
        (map-set skill-endorsements
            { endorser: tx-sender, endorsed-user: endorsed-user, skill-id: skill-id }
            {
                endorsement-strength: endorsement-strength,
                endorsement-date: stacks-block-height,
                evidence-description: evidence-description
            }
        )
        
        ;; Update endorsement count
        (let
            (
                (current-skill-data (map-get? user-skills { user: endorsed-user, skill-id: skill-id }))
            )
            (if (is-some current-skill-data)
                (let
                    (
                        (skill-data (unwrap! current-skill-data ERR-SKILL-NOT-FOUND))
                    )
                    (map-set user-skills
                        { user: endorsed-user, skill-id: skill-id }
                        (merge skill-data { endorsement-count: (+ (get endorsement-count skill-data) u1) })
                    )
                )
                ;; Create new skill entry if doesn't exist
                (map-set user-skills
                    { user: endorsed-user, skill-id: skill-id }
                    {
                        proficiency-level: u1,
                        endorsement-count: u1,
                        self-assessed: false,
                        verified-by-community: false,
                        last-updated: stacks-block-height
                    }
                )
            )
        )
        (ok true)
    )
)

;; Offer tutoring service
(define-public (create-tutoring-service 
    (skill-id uint)
    (hourly-rate uint)
    (availability (string-ascii 100))
    (description (string-ascii 300))
    )
    (let
        (
            (service-id (+ (var-get service-id-counter) u1))
        )
        (asserts! (is-some (map-get? skills { skill-id: skill-id })) ERR-SKILL-NOT-FOUND)
        (asserts! (> hourly-rate u0) ERR-INSUFFICIENT-FUNDS)
        
        (map-set tutoring-services
            { service-id: service-id }
            {
                tutor: tx-sender,
                skill-id: skill-id,
                hourly-rate: hourly-rate,
                availability: availability,
                description: description,
                rating: u0,
                sessions-completed: u0,
                is-active: true
            }
        )
        
        ;; Initialize reputation if not exists
        (if (is-none (map-get? user-reputation { user: tx-sender }))
            (map-set user-reputation
                { user: tx-sender }
                {
                    teaching-score: u0,
                    learning-score: u0,
                    assessment-score: u0,
                    total-sessions: u0,
                    total-earnings: u0,
                    total-assessments: u0,
                    join-date: stacks-block-height
                }
            )
            true
        )
        
        (var-set service-id-counter service-id)
        (ok service-id)
    )
)

;; Book a tutoring session
(define-public (book-session (service-id uint) (duration-hours uint) (scheduled-time uint))
    (let
        (
            (session-id (+ (var-get service-id-counter) u1))
            (service-data (map-get? tutoring-services { service-id: service-id }))
        )
        (asserts! (is-some service-data) ERR-SERVICE-NOT-FOUND)
        (asserts! (> duration-hours u0) ERR-INVALID-DURATION)
        
        (let
            (
                (service (unwrap! service-data ERR-SERVICE-NOT-FOUND))
                (total-cost (* (get hourly-rate service) duration-hours))
            )
            (asserts! (get is-active service) ERR-SERVICE-NOT-FOUND)
            (asserts! (>= (stx-get-balance tx-sender) total-cost) ERR-INSUFFICIENT-FUNDS)
            
            ;; Transfer payment (simplified - in practice would use escrow)
            (try! (stx-transfer? total-cost tx-sender (get tutor service)))
            
            (map-set learning-sessions
                { session-id: session-id }
                {
                    tutor: (get tutor service),
                    learner: tx-sender,
                    service-id: service-id,
                    duration-hours: duration-hours,
                    total-cost: total-cost,
                    status: "pending",
                    scheduled-time: scheduled-time,
                    completion-time: none,
                    learner-rating: none,
                    tutor-rating: none
                }
            )
            
            (var-set service-id-counter session-id)
            (ok session-id)
        )
    )
)

;; Complete a learning session and rate
(define-public (complete-session (session-id uint) (rating uint))
    (let
        (
            (session-data (map-get? learning-sessions { session-id: session-id }))
        )
        (asserts! (is-some session-data) ERR-SERVICE-NOT-FOUND)
        (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-RATING)
        
        (let
            (
                (session (unwrap! session-data ERR-SERVICE-NOT-FOUND))
            )
            (asserts! (or (is-eq tx-sender (get tutor session)) (is-eq tx-sender (get learner session))) ERR-NOT-AUTHORIZED)
            (asserts! (is-eq (get status session) "pending") ERR-SESSION-COMPLETED)
            
            ;; Update session status
            (if (is-eq tx-sender (get learner session))
                (map-set learning-sessions
                    { session-id: session-id }
                    (merge session { 
                        status: "completed", 
                        completion-time: (some stacks-block-height),
                        learner-rating: (some rating)
                    })
                )
                (map-set learning-sessions
                    { session-id: session-id }
                    (merge session { 
                        tutor-rating: (some rating)
                    })
                )
            )
            
            (ok true)
        )
    )
)

;; Community assessment of user skills
(define-public (assess-user-skill 
    (assessed-user principal)
    (skill-id uint)
    (score uint)
    (evidence-hash (string-ascii 64))
    (feedback (string-ascii 200))
    )
    (let
        (
            (assessment-id (+ (var-get assessment-id-counter) u1))
            (assessor-reputation (map-get? user-reputation { user: tx-sender }))
        )
        (asserts! (is-some (map-get? skills { skill-id: skill-id })) ERR-SKILL-NOT-FOUND)
        (asserts! (and (>= score u1) (<= score u100)) ERR-INVALID-RATING)
        (asserts! (not (is-eq tx-sender assessed-user)) ERR-NOT-AUTHORIZED)
        
        ;; Check if already assessed this user for this skill
        (asserts! (is-none (map-get? skill-assessments { assessment-id: assessment-id })) ERR-ALREADY-ASSESSED)
        
        (let
            (
                (weight (if (is-some assessor-reputation)
                            (+ (get assessment-score (unwrap! assessor-reputation (err u1))) u1)
                            u1))
            )
            (map-set skill-assessments
                { assessment-id: assessment-id }
                {
                    assessor: tx-sender,
                    assessed-user: assessed-user,
                    skill-id: skill-id,
                    score: score,
                    evidence-hash: evidence-hash,
                    feedback: feedback,
                    assessment-date: stacks-block-height,
                    weight: weight
                }
            )
            
            (var-set assessment-id-counter assessment-id)
            (ok assessment-id)
        )
    )
)

;; Read-only functions

;; Get skill details
(define-read-only (get-skill (skill-id uint))
    (map-get? skills { skill-id: skill-id })
)

;; Get user skill proficiency
(define-read-only (get-user-skill (user principal) (skill-id uint))
    (map-get? user-skills { user: user, skill-id: skill-id })
)

;; Get tutoring service
(define-read-only (get-tutoring-service (service-id uint))
    (map-get? tutoring-services { service-id: service-id })
)

;; Get learning session
(define-read-only (get-session (session-id uint))
    (map-get? learning-sessions { session-id: session-id })
)

;; Get user reputation
(define-read-only (get-user-reputation (user principal))
    (map-get? user-reputation { user: user })
)

;; Get skill endorsement
(define-read-only (get-endorsement (endorser principal) (endorsed-user principal) (skill-id uint))
    (map-get? skill-endorsements { endorser: endorser, endorsed-user: endorsed-user, skill-id: skill-id })
)

;; Get skill assessment
(define-read-only (get-assessment (assessment-id uint))
    (map-get? skill-assessments { assessment-id: assessment-id })
)

;; Get current counters
(define-read-only (get-counters)
    {
        skills: (var-get skill-id-counter),
        services: (var-get service-id-counter),
        assessments: (var-get assessment-id-counter)
    }
)

