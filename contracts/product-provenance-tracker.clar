;; Product Provenance Tracker
;; This contract tracks products through their entire supply chain journey
;; from origin to consumer, ensuring authenticity and preventing counterfeits

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-data (err u105))

;; Data Variables
(define-data-var product-counter uint u0)

;; Product status enumeration
(define-constant status-created u1)
(define-constant status-in-transit u2)
(define-constant status-at-checkpoint u3)
(define-constant status-delivered u4)
(define-constant status-flagged u5)

;; Data Maps
(define-map products
    { product-id: uint }
    {
        manufacturer: principal,
        product-name: (string-ascii 100),
        origin-location: (string-ascii 100),
        manufacturing-date: uint,
        batch-number: (string-ascii 50),
        current-status: uint,
        current-holder: principal,
        authenticity-verified: bool,
        flagged: bool,
        qr-code-hash: (buff 32)
    }
)

(define-map product-journey
    { product-id: uint, checkpoint-id: uint }
    {
        location: (string-ascii 100),
        timestamp: uint,
        handler: principal,
        temperature: int,
        humidity: uint,
        notes: (string-ascii 200),
        sensor-verified: bool
    }
)

(define-map checkpoint-counter
    { product-id: uint }
    { count: uint }
)

(define-map authorized-handlers
    { handler: principal }
    { authorized: bool, organization: (string-ascii 100) }
)

(define-map product-certificates
    { product-id: uint }
    {
        certificate-hash: (buff 32),
        issuer: principal,
        issue-date: uint,
        expiry-date: uint,
        certificate-type: (string-ascii 50)
    }
)

;; Authorization functions

(define-public (authorize-handler (handler principal) (organization (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-handlers
            { handler: handler }
            { authorized: true, organization: organization }
        ))
    )
)

(define-public (revoke-handler (handler principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-handlers
            { handler: handler }
            { authorized: false, organization: "" }
        ))
    )
)

(define-read-only (is-authorized (handler principal))
    (default-to false
        (get authorized (map-get? authorized-handlers { handler: handler }))
    )
)

;; Product creation and management

(define-public (register-product
    (product-name (string-ascii 100))
    (origin-location (string-ascii 100))
    (manufacturing-date uint)
    (batch-number (string-ascii 50))
    (qr-code-hash (buff 32))
)
    (let
        (
            (product-id (+ (var-get product-counter) u1))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (> (len product-name) u0) err-invalid-data)
        (asserts! (> (len origin-location) u0) err-invalid-data)
        
        (map-set products
            { product-id: product-id }
            {
                manufacturer: tx-sender,
                product-name: product-name,
                origin-location: origin-location,
                manufacturing-date: manufacturing-date,
                batch-number: batch-number,
                current-status: status-created,
                current-holder: tx-sender,
                authenticity-verified: true,
                flagged: false,
                qr-code-hash: qr-code-hash
            }
        )
        
        (map-set checkpoint-counter
            { product-id: product-id }
            { count: u0 }
        )
        
        (var-set product-counter product-id)
        (ok product-id)
    )
)

(define-public (add-checkpoint
    (product-id uint)
    (location (string-ascii 100))
    (temperature int)
    (humidity uint)
    (notes (string-ascii 200))
    (sensor-verified bool)
)
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
            (current-count (default-to u0 
                (get count (map-get? checkpoint-counter { product-id: product-id }))
            ))
            (new-checkpoint-id (+ current-count u1))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (> (len location) u0) err-invalid-data)
        
        (map-set product-journey
            { product-id: product-id, checkpoint-id: new-checkpoint-id }
            {
                location: location,
                timestamp: stacks-block-height,
                handler: tx-sender,
                temperature: temperature,
                humidity: humidity,
                notes: notes,
                sensor-verified: sensor-verified
            }
        )
        
        (map-set checkpoint-counter
            { product-id: product-id }
            { count: new-checkpoint-id }
        )
        
        (ok new-checkpoint-id)
    )
)

(define-public (update-product-status (product-id uint) (new-status uint))
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (<= new-status status-flagged) err-invalid-status)
        
        (ok (map-set products
            { product-id: product-id }
            (merge product { current-status: new-status })
        ))
    )
)

(define-public (transfer-custody (product-id uint) (new-holder principal))
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (is-authorized new-holder) err-unauthorized)
        (asserts! (is-eq (get current-holder product) tx-sender) err-unauthorized)
        
        (ok (map-set products
            { product-id: product-id }
            (merge product { 
                current-holder: new-holder,
                current-status: status-in-transit 
            })
        ))
    )
)

(define-public (flag-product (product-id uint) (reason (string-ascii 200)))
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        
        (ok (map-set products
            { product-id: product-id }
            (merge product { 
                flagged: true,
                current-status: status-flagged,
                authenticity-verified: false
            })
        ))
    )
)

(define-public (issue-certificate
    (product-id uint)
    (certificate-hash (buff 32))
    (expiry-date uint)
    (certificate-type (string-ascii 50))
)
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        
        (ok (map-set product-certificates
            { product-id: product-id }
            {
                certificate-hash: certificate-hash,
                issuer: tx-sender,
                issue-date: stacks-block-height,
                expiry-date: expiry-date,
                certificate-type: certificate-type
            }
        ))
    )
)

;; Read-only functions

(define-read-only (get-product (product-id uint))
    (map-get? products { product-id: product-id })
)

(define-read-only (get-checkpoint (product-id uint) (checkpoint-id uint))
    (map-get? product-journey { product-id: product-id, checkpoint-id: checkpoint-id })
)

(define-read-only (get-checkpoint-count (product-id uint))
    (default-to u0
        (get count (map-get? checkpoint-counter { product-id: product-id }))
    )
)

(define-read-only (get-certificate (product-id uint))
    (map-get? product-certificates { product-id: product-id })
)

(define-read-only (get-total-products)
    (ok (var-get product-counter))
)

(define-read-only (verify-qr-code (product-id uint) (qr-hash (buff 32)))
    (match (map-get? products { product-id: product-id })
        product (ok (is-eq (get qr-code-hash product) qr-hash))
        (err err-not-found)
    )
)

(define-read-only (is-product-authentic (product-id uint))
    (match (map-get? products { product-id: product-id })
        product (ok (and 
            (get authenticity-verified product)
            (not (get flagged product))
        ))
        (err err-not-found)
    )
)

