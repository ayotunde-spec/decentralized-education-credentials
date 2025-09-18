;; title: credential-vault
;; version: 1.0.0
;; summary: Academic credential storage and verification system
;; description: Stores immutable academic credentials with cryptographic verification,
;; manages student access permissions, and provides automated degree audit tracking

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-CREDENTIAL-NOT-FOUND (err u101))
(define-constant ERR-CREDENTIAL-EXISTS (err u102))
(define-constant ERR-INVALID-INSTITUTION (err u103))
(define-constant ERR-ACCESS-DENIED (err u104))
(define-constant ERR-INVALID-GRADE (err u105))
(define-constant ERR-CREDENTIAL-REVOKED (err u106))

;; Data variables
(define-data-var credential-id-counter uint u0)
(define-data-var admin principal tx-sender)

;; Credential structure
(define-map credentials
    { credential-id: uint }
    {
        student: principal,
        institution: principal,
        credential-type: (string-ascii 50),
        subject: (string-ascii 100),
        grade: (string-ascii 10),
        credits: uint,
        issue-date: uint,
        expiry-date: (optional uint),
        is-revoked: bool,
        metadata-hash: (string-ascii 64)
    }
)

;; Institution registry
(define-map authorized-institutions
    { institution: principal }
    {
        name: (string-ascii 100),
        country: (string-ascii 50),
        accreditation-level: uint,
        is-active: bool,
        registration-date: uint
    }
)

;; Student permissions for credential access
(define-map credential-permissions
    { credential-id: uint, accessor: principal }
    {
        permission-type: (string-ascii 20),
        granted-at: uint,
        expires-at: (optional uint)
    }
)

;; Student degree progress tracking
(define-map degree-progress
    { student: principal, program-id: (string-ascii 50) }
    {
        total-credits-required: uint,
        credits-completed: uint,
        gpa: uint,
        status: (string-ascii 20),
        expected-graduation: uint
    }
)

;; Public functions

;; Register a new institution
(define-public (register-institution (name (string-ascii 100)) (country (string-ascii 50)) (accreditation-level uint))
    (begin
        (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
        (asserts! (< accreditation-level u6) ERR-INVALID-INSTITUTION)
        (map-set authorized-institutions
            { institution: tx-sender }
            {
                name: name,
                country: country,
                accreditation-level: accreditation-level,
                is-active: true,
                registration-date: stacks-block-height
            }
        )
        (ok true)
    )
)

;; Issue a new credential
(define-public (issue-credential 
    (student principal) 
    (credential-type (string-ascii 50))
    (subject (string-ascii 100))
    (grade (string-ascii 10))
    (credits uint)
    (expiry-date (optional uint))
    (metadata-hash (string-ascii 64))
    )
    (let
        (
            (credential-id (+ (var-get credential-id-counter) u1))
            (institution-data (map-get? authorized-institutions { institution: tx-sender }))
        )
        (asserts! (is-some institution-data) ERR-INVALID-INSTITUTION)
        (asserts! (get is-active (unwrap! institution-data ERR-INVALID-INSTITUTION)) ERR-INVALID-INSTITUTION)
        (asserts! (> credits u0) ERR-INVALID-GRADE)
        
        (map-set credentials
            { credential-id: credential-id }
            {
                student: student,
                institution: tx-sender,
                credential-type: credential-type,
                subject: subject,
                grade: grade,
                credits: credits,
                issue-date: stacks-block-height,
                expiry-date: expiry-date,
                is-revoked: false,
                metadata-hash: metadata-hash
            }
        )
        
        (var-set credential-id-counter credential-id)
        (ok credential-id)
    )
)

;; Grant access permission to credential
(define-public (grant-credential-access 
    (credential-id uint) 
    (accessor principal) 
    (permission-type (string-ascii 20))
    (expires-at (optional uint))
    )
    (let
        (
            (credential-data (map-get? credentials { credential-id: credential-id }))
        )
        (asserts! (is-some credential-data) ERR-CREDENTIAL-NOT-FOUND)
        (asserts! (is-eq tx-sender (get student (unwrap! credential-data ERR-CREDENTIAL-NOT-FOUND))) ERR-NOT-AUTHORIZED)
        
        (map-set credential-permissions
            { credential-id: credential-id, accessor: accessor }
            {
                permission-type: permission-type,
                granted-at: stacks-block-height,
                expires-at: expires-at
            }
        )
        (ok true)
    )
)

;; Revoke credential access
(define-public (revoke-credential-access (credential-id uint) (accessor principal))
    (let
        (
            (credential-data (map-get? credentials { credential-id: credential-id }))
        )
        (asserts! (is-some credential-data) ERR-CREDENTIAL-NOT-FOUND)
        (asserts! (is-eq tx-sender (get student (unwrap! credential-data ERR-CREDENTIAL-NOT-FOUND))) ERR-NOT-AUTHORIZED)
        
        (map-delete credential-permissions { credential-id: credential-id, accessor: accessor })
        (ok true)
    )
)

;; Update degree progress
(define-public (update-degree-progress 
    (student principal)
    (program-id (string-ascii 50))
    (total-credits-required uint)
    (credits-completed uint)
    (gpa uint)
    (status (string-ascii 20))
    (expected-graduation uint)
    )
    (begin
        (asserts! (is-some (map-get? authorized-institutions { institution: tx-sender })) ERR-INVALID-INSTITUTION)
        (asserts! (<= credits-completed total-credits-required) ERR-INVALID-GRADE)
        (asserts! (<= gpa u400) ERR-INVALID-GRADE) ;; Assuming 4.00 GPA scale * 100
        
        (map-set degree-progress
            { student: student, program-id: program-id }
            {
                total-credits-required: total-credits-required,
                credits-completed: credits-completed,
                gpa: gpa,
                status: status,
                expected-graduation: expected-graduation
            }
        )
        (ok true)
    )
)

;; Revoke a credential (institution only)
(define-public (revoke-credential (credential-id uint))
    (let
        (
            (credential-data (map-get? credentials { credential-id: credential-id }))
        )
        (asserts! (is-some credential-data) ERR-CREDENTIAL-NOT-FOUND)
        (asserts! (is-eq tx-sender (get institution (unwrap! credential-data ERR-CREDENTIAL-NOT-FOUND))) ERR-NOT-AUTHORIZED)
        
        (map-set credentials
            { credential-id: credential-id }
            (merge (unwrap! credential-data ERR-CREDENTIAL-NOT-FOUND) { is-revoked: true })
        )
        (ok true)
    )
)

;; Read-only functions

;; Get credential details
(define-read-only (get-credential (credential-id uint))
    (map-get? credentials { credential-id: credential-id })
)

;; Check if accessor has permission to view credential
(define-read-only (has-credential-access (credential-id uint) (accessor principal))
    (let
        (
            (permission-data (map-get? credential-permissions { credential-id: credential-id, accessor: accessor }))
            (credential-data (map-get? credentials { credential-id: credential-id }))
        )
        (if (is-some credential-data)
            (if (is-eq accessor (get student (unwrap! credential-data (err false))))
                (ok true) ;; Student always has access to their own credentials
                (if (is-some permission-data)
                    (let
                        (
                            (permission (unwrap! permission-data (err false)))
                        )
                        (if (is-some (get expires-at permission))
                            (ok (< stacks-block-height (unwrap-panic (get expires-at permission))))
                            (ok true)
                        )
                    )
                    (ok false)
                )
            )
            (err false)
        )
    )
)

;; Get institution details
(define-read-only (get-institution (institution principal))
    (map-get? authorized-institutions { institution: institution })
)

;; Get degree progress
(define-read-only (get-degree-progress (student principal) (program-id (string-ascii 50)))
    (map-get? degree-progress { student: student, program-id: program-id })
)

;; Verify credential authenticity
(define-read-only (verify-credential (credential-id uint) (expected-hash (string-ascii 64)))
    (let
        (
            (credential-data (map-get? credentials { credential-id: credential-id }))
        )
        (if (is-some credential-data)
            (let
                (
                    (credential (unwrap-panic credential-data))
                )
                (and
                    (is-eq (get metadata-hash credential) expected-hash)
                    (not (get is-revoked credential))
                )
            )
            false
        )
    )
)

;; Get current credential counter
(define-read-only (get-credential-counter)
    (var-get credential-id-counter)
)

