;; Ethical Sourcing Verification
;; This contract verifies fair labor practices, environmental impact, and ethical standards
;; throughout the supply chain, rewarding compliant suppliers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-data (err u203))
(define-constant err-audit-failed (err u204))
(define-constant err-insufficient-reputation (err u205))

;; Data Variables
(define-data-var supplier-counter uint u0)
(define-data-var audit-counter uint u0)
(define-data-var certification-counter uint u0)

;; Helper functions
(define-private (min (a uint) (b uint))
    (if (<= a b) a b)
)

;; Certification types
(define-constant cert-fair-trade u1)
(define-constant cert-organic u2)
(define-constant cert-carbon-neutral u3)
(define-constant cert-ethical-labor u4)
(define-constant cert-sustainable u5)

;; Audit status
(define-constant audit-pending u1)
(define-constant audit-passed u2)
(define-constant audit-failed u3)
(define-constant audit-expired u4)

;; Data Maps
(define-map suppliers
    { supplier-id: uint }
    {
        supplier-address: principal,
        company-name: (string-ascii 100),
        location: (string-ascii 100),
        industry: (string-ascii 50),
        reputation-score: uint,
        total-audits: uint,
        passed-audits: uint,
        active: bool,
        registration-date: uint
    }
)

(define-map supplier-audits
    { audit-id: uint }
    {
        supplier-id: uint,
        auditor: principal,
        audit-type: (string-ascii 50),
        audit-date: uint,
        status: uint,
        labor-score: uint,
        environmental-score: uint,
        compliance-score: uint,
        notes: (string-ascii 300),
        evidence-hash: (buff 32)
    }
)

(define-map certifications
    { certification-id: uint }
    {
        supplier-id: uint,
        cert-type: uint,
        issuer: principal,
        issue-date: uint,
        expiry-date: uint,
        valid: bool,
        certificate-hash: (buff 32)
    }
)

(define-map environmental-tracking
    { supplier-id: uint, tracking-period: uint }
    {
        carbon-emissions: uint,
        water-usage: uint,
        waste-produced: uint,
        renewable-energy-percent: uint,
        timestamp: uint
    }
)

(define-map labor-conditions
    { supplier-id: uint, report-id: uint }
    {
        fair-wages: bool,
        safe-conditions: bool,
        reasonable-hours: bool,
        no-child-labor: bool,
        workers-rights: bool,
        report-date: uint,
        inspector: principal
    }
)

(define-map authorized-auditors
    { auditor: principal }
    { authorized: bool, organization: (string-ascii 100), specialization: (string-ascii 50) }
)

(define-map transparency-reports
    { supplier-id: uint }
    {
        public-report-hash: (buff 32),
        last-updated: uint,
        compliance-rating: uint,
        ethical-rating: uint,
        environmental-rating: uint
    }
)

;; Authorization functions

(define-public (authorize-auditor (auditor principal) (organization (string-ascii 100)) (specialization (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-auditors
            { auditor: auditor }
            { authorized: true, organization: organization, specialization: specialization }
        ))
    )
)

(define-public (revoke-auditor (auditor principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-auditors
            { auditor: auditor }
            { authorized: false, organization: "", specialization: "" }
        ))
    )
)

(define-read-only (is-authorized-auditor (auditor principal))
    (default-to false
        (get authorized (map-get? authorized-auditors { auditor: auditor }))
    )
)

;; Supplier management

(define-public (register-supplier
    (company-name (string-ascii 100))
    (location (string-ascii 100))
    (industry (string-ascii 50))
)
    (let
        (
            (supplier-id (+ (var-get supplier-counter) u1))
        )
        (asserts! (> (len company-name) u0) err-invalid-data)
        (asserts! (> (len location) u0) err-invalid-data)
        
        (map-set suppliers
            { supplier-id: supplier-id }
            {
                supplier-address: tx-sender,
                company-name: company-name,
                location: location,
                industry: industry,
                reputation-score: u50,
                total-audits: u0,
                passed-audits: u0,
                active: true,
                registration-date: stacks-block-height
            }
        )
        
        (var-set supplier-counter supplier-id)
        (ok supplier-id)
    )
)

(define-public (conduct-audit
    (supplier-id uint)
    (audit-type (string-ascii 50))
    (labor-score uint)
    (environmental-score uint)
    (compliance-score uint)
    (notes (string-ascii 300))
    (evidence-hash (buff 32))
)
    (let
        (
            (audit-id (+ (var-get audit-counter) u1))
            (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
            (average-score (/ (+ (+ labor-score environmental-score) compliance-score) u3))
            (passed (>= average-score u70))
            (new-status (if passed audit-passed audit-failed))
        )
        (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
        (asserts! (<= labor-score u100) err-invalid-data)
        (asserts! (<= environmental-score u100) err-invalid-data)
        (asserts! (<= compliance-score u100) err-invalid-data)
        
        (map-set supplier-audits
            { audit-id: audit-id }
            {
                supplier-id: supplier-id,
                auditor: tx-sender,
                audit-type: audit-type,
                audit-date: stacks-block-height,
                status: new-status,
                labor-score: labor-score,
                environmental-score: environmental-score,
                compliance-score: compliance-score,
                notes: notes,
                evidence-hash: evidence-hash
            }
        )
        
        (map-set suppliers
            { supplier-id: supplier-id }
            (merge supplier {
                total-audits: (+ (get total-audits supplier) u1),
                passed-audits: (if passed 
                    (+ (get passed-audits supplier) u1)
                    (get passed-audits supplier)
                ),
                reputation-score: (if passed
                    (min (+ (get reputation-score supplier) u5) u100)
                    (if (> (get reputation-score supplier) u10)
                        (- (get reputation-score supplier) u10)
                        u0
                    )
                )
            })
        )
        
        (var-set audit-counter audit-id)
        (ok audit-id)
    )
)

(define-public (issue-certification
    (supplier-id uint)
    (cert-type uint)
    (expiry-date uint)
    (certificate-hash (buff 32))
)
    (let
        (
            (certification-id (+ (var-get certification-counter) u1))
            (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
        )
        (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
        (asserts! (<= cert-type cert-sustainable) err-invalid-data)
        (asserts! (>= (get reputation-score supplier) u60) err-insufficient-reputation)
        
        (map-set certifications
            { certification-id: certification-id }
            {
                supplier-id: supplier-id,
                cert-type: cert-type,
                issuer: tx-sender,
                issue-date: stacks-block-height,
                expiry-date: expiry-date,
                valid: true,
                certificate-hash: certificate-hash
            }
        )
        
        (var-set certification-counter certification-id)
        (ok certification-id)
    )
)

(define-public (record-environmental-data
    (supplier-id uint)
    (tracking-period uint)
    (carbon-emissions uint)
    (water-usage uint)
    (waste-produced uint)
    (renewable-energy-percent uint)
)
    (let
        (
            (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get supplier-address supplier)) err-unauthorized)
        (asserts! (<= renewable-energy-percent u100) err-invalid-data)
        
        (ok (map-set environmental-tracking
            { supplier-id: supplier-id, tracking-period: tracking-period }
            {
                carbon-emissions: carbon-emissions,
                water-usage: water-usage,
                waste-produced: waste-produced,
                renewable-energy-percent: renewable-energy-percent,
                timestamp: stacks-block-height
            }
        ))
    )
)

(define-public (report-labor-conditions
    (supplier-id uint)
    (report-id uint)
    (fair-wages bool)
    (safe-conditions bool)
    (reasonable-hours bool)
    (no-child-labor bool)
    (workers-rights bool)
)
    (let
        (
            (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
        )
        (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
        
        (ok (map-set labor-conditions
            { supplier-id: supplier-id, report-id: report-id }
            {
                fair-wages: fair-wages,
                safe-conditions: safe-conditions,
                reasonable-hours: reasonable-hours,
                no-child-labor: no-child-labor,
                workers-rights: workers-rights,
                report-date: stacks-block-height,
                inspector: tx-sender
            }
        ))
    )
)

(define-public (update-transparency-report
    (supplier-id uint)
    (report-hash (buff 32))
    (compliance-rating uint)
    (ethical-rating uint)
    (environmental-rating uint)
)
    (let
        (
            (supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found))
        )
        (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
        (asserts! (<= compliance-rating u100) err-invalid-data)
        (asserts! (<= ethical-rating u100) err-invalid-data)
        (asserts! (<= environmental-rating u100) err-invalid-data)
        
        (ok (map-set transparency-reports
            { supplier-id: supplier-id }
            {
                public-report-hash: report-hash,
                last-updated: stacks-block-height,
                compliance-rating: compliance-rating,
                ethical-rating: ethical-rating,
                environmental-rating: environmental-rating
            }
        ))
    )
)

(define-public (revoke-certification (certification-id uint))
    (let
        (
            (cert (unwrap! (map-get? certifications { certification-id: certification-id }) err-not-found))
        )
        (asserts! (or 
            (is-eq tx-sender contract-owner)
            (is-eq tx-sender (get issuer cert))
        ) err-unauthorized)
        
        (ok (map-set certifications
            { certification-id: certification-id }
            (merge cert { valid: false })
        ))
    )
)

;; Read-only functions

(define-read-only (get-supplier (supplier-id uint))
    (map-get? suppliers { supplier-id: supplier-id })
)

(define-read-only (get-audit (audit-id uint))
    (map-get? supplier-audits { audit-id: audit-id })
)

(define-read-only (get-certification (certification-id uint))
    (map-get? certifications { certification-id: certification-id })
)

(define-read-only (get-environmental-data (supplier-id uint) (tracking-period uint))
    (map-get? environmental-tracking { supplier-id: supplier-id, tracking-period: tracking-period })
)

(define-read-only (get-labor-report (supplier-id uint) (report-id uint))
    (map-get? labor-conditions { supplier-id: supplier-id, report-id: report-id })
)

(define-read-only (get-transparency-report (supplier-id uint))
    (map-get? transparency-reports { supplier-id: supplier-id })
)

(define-read-only (get-supplier-reputation (supplier-id uint))
    (match (map-get? suppliers { supplier-id: supplier-id })
        supplier (ok (get reputation-score supplier))
        (err err-not-found)
    )
)

(define-read-only (is-supplier-certified (supplier-id uint) (cert-type uint))
    (ok false)
)

(define-read-only (get-total-suppliers)
    (ok (var-get supplier-counter))
)

(define-read-only (calculate-audit-pass-rate (supplier-id uint))
    (match (map-get? suppliers { supplier-id: supplier-id })
        supplier 
            (if (> (get total-audits supplier) u0)
                (ok (/ (* (get passed-audits supplier) u100) (get total-audits supplier)))
                (ok u0)
            )
        (err err-not-found)
    )
)

