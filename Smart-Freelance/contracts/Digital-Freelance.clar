;; DecentraLance: Professional Blockchain Freelance Platform Contract
;; 
;; An autonomous blockchain-based freelance marketplace that facilitates secure,
;; transparent professional engagements between service providers and clients.
;; The platform implements automated escrow management, milestone-based project
;; tracking, decentralized dispute resolution, and comprehensive reputation
;; systems. All transactions and agreements are cryptographically secured
;; and permanently recorded on-chain for complete transparency.

;; Error constants for contract operations
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-AGREEMENT-ALREADY-EXISTS (err u101))
(define-constant ERR-AGREEMENT-NOT-FOUND (err u102))
(define-constant ERR-INVALID-STATE-TRANSITION (err u103))
(define-constant ERR-INSUFFICIENT-PAYMENT-AMOUNT (err u104))
(define-constant ERR-INVALID-PRINCIPAL-ADDRESS (err u105))
(define-constant ERR-INVALID-INPUT-PARAMETERS (err u106))
(define-constant ERR-PLATFORM-MAINTENANCE-MODE (err u107))
(define-constant ERR-INVALID-TIMELINE-SPECIFICATION (err u108))
(define-constant ERR-RATING-OUT-OF-BOUNDS (err u109))
(define-constant ERR-SELF-ENGAGEMENT-PROHIBITED (err u110))
(define-constant ERR-DISPUTE-DEADLINE-EXCEEDED (err u111))
(define-constant ERR-FUNDS-ALREADY-RELEASED (err u112))
(define-constant ERR-INSUFFICIENT-BALANCE (err u113))
(define-constant ERR-MILESTONE-ALREADY-DEFINED (err u114))
(define-constant ERR-INVALID-MILESTONE-IDENTIFIER (err u115))

;; Platform configuration variables
(define-data-var platform-administrator principal tx-sender)
(define-data-var total-agreements-count uint u0)
(define-data-var platform-operational-status bool true)
(define-data-var minimum-engagement-value uint u1000000)
(define-data-var platform-fee-percentage uint u250)
(define-data-var dispute-resolution-timeout uint u1008)

;; Core data structures for platform operations

;; Professional service agreements with integrated escrow
(define-map service-agreements
    { agreement-id: uint }
    {
        provider-address: principal,
        client-address: principal,
        creation-timestamp: uint,
        deadline-timestamp: uint,
        compensation-amount: uint,
        current-status: (string-ascii 30),
        payment-released: bool,
        completion-timestamp: (optional uint),
        escrow-balance: uint
    }
)

;; Service provider reputation and performance tracking
(define-map provider-profiles
    { provider-address: principal }
    {
        average-rating: uint,
        total-engagements: uint,
        completed-engagements: uint,
        registration-timestamp: uint,
        total-earnings: uint,
        verification-status: bool
    }
)

;; Client engagement history and spending patterns
(define-map client-profiles
    { client-address: principal }
    {
        total-engagements: uint,
        registration-timestamp: uint,
        total-spent: uint,
        reliability-score: uint,
        payment-rating: uint
    }
)

;; Dispute management and resolution tracking
(define-map agreement-disputes
    { dispute-agreement-id: uint }
    {
        initiator-address: principal,
        dispute-status: (string-ascii 25),
        resolution-decision: bool,
        creation-timestamp: uint,
        resolution-deadline: uint
    }
)

;; Project milestone definitions and tracking
(define-map engagement-milestones
    { engagement-id: uint, milestone-number: uint }
    {
        payment-amount: uint,
        completion-status: bool,
        delivery-timestamp: (optional uint),
        approval-status: bool,
        review-deadline: uint
    }
)

;; Individual performance ratings for quality tracking
(define-map provider-ratings
    { provider-address: principal, rating-block: uint }
    {
        score: uint,
        timestamp: uint
    }
)

;; Administrative functions for platform management

;; Transfer platform administrative control
(define-public (transfer-administration (new-administrator principal))
    (begin
        (asserts! (is-eq tx-sender (var-get platform-administrator)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-valid-principal new-administrator) ERR-INVALID-PRINCIPAL-ADDRESS)
        (var-set platform-administrator new-administrator)
        (ok true)
    )
)

;; Control platform operational state
(define-public (set-platform-status (operational-status bool))
    (begin
        (asserts! (is-eq tx-sender (var-get platform-administrator)) ERR-UNAUTHORIZED-ACCESS)
        (var-set platform-operational-status operational-status)
        (ok true)
    )
)

;; Update platform commission structure
(define-public (update-platform-fee (fee-percentage uint))
    (begin
        (asserts! (is-eq tx-sender (var-get platform-administrator)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (<= fee-percentage u1000) ERR-INVALID-INPUT-PARAMETERS)
        (var-set platform-fee-percentage fee-percentage)
        (ok true)
    )
)

;; Configure minimum engagement thresholds
(define-public (set-minimum-engagement (minimum-value uint))
    (begin
        (asserts! (is-eq tx-sender (var-get platform-administrator)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (>= minimum-value u100000) ERR-INVALID-INPUT-PARAMETERS)
        (var-set minimum-engagement-value minimum-value)
        (ok true)
    )
)

;; Core agreement lifecycle management with escrow integration

;; Create new service agreement with automatic fund escrow
(define-public (create-service-agreement
    (engagement-id uint)
    (provider-principal principal)
    (start-timestamp uint)
    (completion-deadline uint)
    (total-payment uint))
    
    (let ((platform-active (var-get platform-operational-status))
          (existing-agreement (get-agreement-details engagement-id))
          (platform-commission (calculate-platform-fee total-payment)))
        
        (asserts! platform-active ERR-PLATFORM-MAINTENANCE-MODE)
        (asserts! (is-none existing-agreement) ERR-AGREEMENT-ALREADY-EXISTS)
        (asserts! (>= completion-deadline start-timestamp) ERR-INVALID-TIMELINE-SPECIFICATION)
        (asserts! (>= total-payment (var-get minimum-engagement-value)) ERR-INSUFFICIENT-PAYMENT-AMOUNT)
        (asserts! (is-valid-principal provider-principal) ERR-INVALID-PRINCIPAL-ADDRESS)
        (asserts! (not (is-eq provider-principal tx-sender)) ERR-SELF-ENGAGEMENT-PROHIBITED)
        (asserts! (>= (stx-get-balance tx-sender) (+ total-payment platform-commission)) ERR-INSUFFICIENT-BALANCE)
        
        (try! (stx-transfer? (+ total-payment platform-commission) tx-sender (as-contract tx-sender)))
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            {
                provider-address: provider-principal,
                client-address: tx-sender,
                creation-timestamp: start-timestamp,
                deadline-timestamp: completion-deadline,
                compensation-amount: total-payment,
                current-status: "awaiting-acceptance",
                payment-released: false,
                completion-timestamp: none,
                escrow-balance: (+ total-payment platform-commission)
            }
        )
        
        (update-provider-profile provider-principal)
        (update-client-profile tx-sender)
        (var-set total-agreements-count (+ (var-get total-agreements-count) u1))
        (ok engagement-id)
    )
)

;; Provider accepts the service agreement
(define-public (accept-service-agreement (engagement-id uint))
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND)))
        
        (asserts! (is-eq (get current-status agreement-data) "awaiting-acceptance") ERR-INVALID-STATE-TRANSITION)
        (asserts! (is-eq tx-sender (get provider-address agreement-data)) ERR-UNAUTHORIZED-ACCESS)
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            (merge agreement-data { current-status: "in-progress" })
        )
        (ok true)
    )
)

;; Provider submits work for client review
(define-public (submit-work-for-review (engagement-id uint))
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND)))
        
        (asserts! (is-eq (get current-status agreement-data) "in-progress") ERR-INVALID-STATE-TRANSITION)
        (asserts! (is-eq tx-sender (get provider-address agreement-data)) ERR-UNAUTHORIZED-ACCESS)
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            (merge agreement-data { current-status: "under-review" })
        )
        (ok true)
    )
)

;; Client approves work and releases escrowed payment
(define-public (approve-work-and-pay (engagement-id uint))
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND))
          (payment-amount (get compensation-amount agreement-data))
          (platform-commission (calculate-platform-fee payment-amount)))
        
        (asserts! (is-eq (get current-status agreement-data) "under-review") ERR-INVALID-STATE-TRANSITION)
        (asserts! (is-eq tx-sender (get client-address agreement-data)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (get payment-released agreement-data)) ERR-FUNDS-ALREADY-RELEASED)
        
        (try! (as-contract (stx-transfer? payment-amount tx-sender (get provider-address agreement-data))))
        (try! (as-contract (stx-transfer? platform-commission tx-sender (var-get platform-administrator))))
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            (merge agreement-data { 
                current-status: "completed",
                payment-released: true,
                completion-timestamp: (some block-height)
            })
        )
        
        (update-provider-completion (get provider-address agreement-data))
        (ok true)
    )
)

;; Client requests revisions to submitted work
(define-public (request-revisions (engagement-id uint))
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND)))
        
        (asserts! (is-eq (get current-status agreement-data) "under-review") ERR-INVALID-STATE-TRANSITION)
        (asserts! (is-eq tx-sender (get client-address agreement-data)) ERR-UNAUTHORIZED-ACCESS)
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            (merge agreement-data { current-status: "revisions-requested" })
        )
        (ok true)
    )
)

;; Provider submits revised work
(define-public (submit-revisions (engagement-id uint))
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND)))
        
        (asserts! (is-eq (get current-status agreement-data) "revisions-requested") ERR-INVALID-STATE-TRANSITION)
        (asserts! (is-eq tx-sender (get provider-address agreement-data)) ERR-UNAUTHORIZED-ACCESS)
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            (merge agreement-data { current-status: "under-review" })
        )
        (ok true)
    )
)

;; Cancel agreement and return funds to client
(define-public (cancel-agreement (engagement-id uint))
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND))
          (refund-amount (get escrow-balance agreement-data)))
        
        (asserts! (or (is-eq tx-sender (get provider-address agreement-data))
                      (is-eq tx-sender (get client-address agreement-data))) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq (get current-status agreement-data) "awaiting-acceptance") ERR-INVALID-STATE-TRANSITION)
        (asserts! (not (get payment-released agreement-data)) ERR-FUNDS-ALREADY-RELEASED)
        
        (try! (as-contract (stx-transfer? refund-amount tx-sender (get client-address agreement-data))))
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            (merge agreement-data { 
                current-status: "cancelled",
                escrow-balance: u0
            })
        )
        (ok true)
    )
)

;; Dispute resolution system implementation

;; Initiate formal dispute process
(define-public (create-dispute (engagement-id uint))
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND)))
        
        (asserts! (or (is-eq tx-sender (get provider-address agreement-data))
                      (is-eq tx-sender (get client-address agreement-data))) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (is-eq (get current-status agreement-data) "completed")) ERR-INVALID-STATE-TRANSITION)
        
        (map-set agreement-disputes
            { dispute-agreement-id: engagement-id }
            {
                initiator-address: tx-sender,
                dispute-status: "pending-resolution",
                resolution-decision: false,
                creation-timestamp: block-height,
                resolution-deadline: (+ block-height (var-get dispute-resolution-timeout))
            }
        )
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            (merge agreement-data { current-status: "disputed" })
        )
        (ok true)
    )
)

;; Administrative dispute resolution with payment allocation
(define-public (resolve-dispute
    (engagement-id uint)
    (award-to-provider bool))
    
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND))
          (dispute-data (unwrap! (get-dispute-details engagement-id) ERR-AGREEMENT-NOT-FOUND))
          (payment-amount (get compensation-amount agreement-data))
          (platform-commission (calculate-platform-fee payment-amount)))
        
        (asserts! (is-eq tx-sender (var-get platform-administrator)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq (get current-status agreement-data) "disputed") ERR-INVALID-STATE-TRANSITION)
        (asserts! (<= block-height (get resolution-deadline dispute-data)) ERR-DISPUTE-DEADLINE-EXCEEDED)
        (asserts! (not (get payment-released agreement-data)) ERR-FUNDS-ALREADY-RELEASED)
        
        (if award-to-provider
            (begin
                (try! (as-contract (stx-transfer? payment-amount tx-sender (get provider-address agreement-data))))
                (update-provider-completion (get provider-address agreement-data))
            )
            (try! (as-contract (stx-transfer? payment-amount tx-sender (get client-address agreement-data))))
        )
        
        (try! (as-contract (stx-transfer? platform-commission tx-sender (var-get platform-administrator))))
        
        (map-set agreement-disputes
            { dispute-agreement-id: engagement-id }
            (merge dispute-data {
                dispute-status: "resolved",
                resolution-decision: award-to-provider
            })
        )
        
        (map-set service-agreements
            { agreement-id: engagement-id }
            (merge agreement-data { 
                current-status: (if award-to-provider "completed" "client-favored"),
                payment-released: true
            })
        )
        (ok true)
    )
)

;; Reputation and quality assurance system

;; Submit performance rating for completed engagement
(define-public (rate-provider-performance
    (provider-address principal)
    (rating-score uint))
    
    (let ((provider-data (get-provider-profile provider-address)))
        
        (asserts! (is-valid-principal provider-address) ERR-INVALID-PRINCIPAL-ADDRESS)
        (asserts! (is-valid-rating rating-score) ERR-RATING-OUT-OF-BOUNDS)
        (asserts! (not (is-eq tx-sender provider-address)) ERR-SELF-ENGAGEMENT-PROHIBITED)
        
        (map-set provider-ratings
            { provider-address: provider-address, rating-block: block-height }
            {
                score: rating-score,
                timestamp: block-height
            }
        )
        
        (match provider-data
            existing-data
            (begin
                (map-set provider-profiles
                    { provider-address: provider-address }
                    (merge existing-data {
                        average-rating: (calculate-average-rating 
                            (get average-rating existing-data)
                            (get total-engagements existing-data)
                            rating-score)
                    })
                )
                (ok true)
            )
            (ok false)
        )
    )
)

;; Administrative provider verification
(define-public (verify-provider (provider-address principal))
    (let ((provider-data (get-provider-profile provider-address)))
        
        (asserts! (is-eq tx-sender (var-get platform-administrator)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-valid-principal provider-address) ERR-INVALID-PRINCIPAL-ADDRESS)
        
        (match provider-data
            existing-data
            (begin
                (map-set provider-profiles
                    { provider-address: provider-address }
                    (merge existing-data { verification-status: true })
                )
                (ok true)
            )
            (ok false)
        )
    )
)

;; Milestone management for complex projects

;; Define project milestone with payment schedule
(define-public (create-milestone
    (engagement-id uint)
    (milestone-number uint)
    (payment-amount uint)
    (review-deadline uint))
    
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND))
          (validated-number (validate-milestone-number milestone-number))
          (existing-milestone (get-milestone-details engagement-id validated-number)))
        
        (asserts! (or (is-eq tx-sender (get provider-address agreement-data))
                      (is-eq tx-sender (get client-address agreement-data))) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (> payment-amount u0) ERR-INVALID-INPUT-PARAMETERS)
        (asserts! (> review-deadline block-height) ERR-INVALID-TIMELINE-SPECIFICATION)
        (asserts! (> validated-number u0) ERR-INVALID-MILESTONE-IDENTIFIER)
        (asserts! (is-none existing-milestone) ERR-MILESTONE-ALREADY-DEFINED)
        
        (map-set engagement-milestones
            { engagement-id: engagement-id, milestone-number: validated-number }
            {
                payment-amount: payment-amount,
                completion-status: false,
                delivery-timestamp: none,
                approval-status: false,
                review-deadline: review-deadline
            }
        )
        (ok true)
    )
)

;; Mark milestone as completed by provider
(define-public (complete-milestone
    (engagement-id uint)
    (milestone-number uint))
    
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND))
          (validated-number (validate-milestone-number milestone-number))
          (milestone-data (unwrap! (get-milestone-details engagement-id validated-number) ERR-AGREEMENT-NOT-FOUND)))
        
        (asserts! (is-eq tx-sender (get provider-address agreement-data)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (> validated-number u0) ERR-INVALID-MILESTONE-IDENTIFIER)
        (asserts! (not (get completion-status milestone-data)) ERR-INVALID-STATE-TRANSITION)
        
        (map-set engagement-milestones
            { engagement-id: engagement-id, milestone-number: validated-number }
            (merge milestone-data {
                completion-status: true,
                delivery-timestamp: (some block-height)
            })
        )
        (ok true)
    )
)

;; Client approval of completed milestone
(define-public (approve-milestone
    (engagement-id uint)
    (milestone-number uint))
    
    (let ((agreement-data (unwrap! (get-agreement-details engagement-id) ERR-AGREEMENT-NOT-FOUND))
          (validated-number (validate-milestone-number milestone-number))
          (milestone-data (unwrap! (get-milestone-details engagement-id validated-number) ERR-AGREEMENT-NOT-FOUND)))
        
        (asserts! (is-eq tx-sender (get client-address agreement-data)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (> validated-number u0) ERR-INVALID-MILESTONE-IDENTIFIER)
        (asserts! (get completion-status milestone-data) ERR-INVALID-STATE-TRANSITION)
        (asserts! (not (get approval-status milestone-data)) ERR-INVALID-STATE-TRANSITION)
        
        (map-set engagement-milestones
            { engagement-id: engagement-id, milestone-number: validated-number }
            (merge milestone-data { approval-status: true })
        )
        (ok true)
    )
)

;; Public read-only functions for data access

(define-read-only (get-agreement-details (engagement-id uint))
    (map-get? service-agreements { agreement-id: engagement-id })
)

(define-read-only (get-provider-profile (provider-address principal))
    (map-get? provider-profiles { provider-address: provider-address })
)

(define-read-only (get-client-profile (client-address principal))
    (map-get? client-profiles { client-address: client-address })
)

(define-read-only (get-dispute-details (engagement-id uint))
    (map-get? agreement-disputes { dispute-agreement-id: engagement-id })
)

(define-read-only (get-platform-administrator)
    (var-get platform-administrator)
)

(define-read-only (get-platform-statistics)
    {
        total-agreements: (var-get total-agreements-count),
        commission-rate: (var-get platform-fee-percentage),
        minimum-value: (var-get minimum-engagement-value),
        operational-status: (var-get platform-operational-status),
        dispute-timeout: (var-get dispute-resolution-timeout)
    }
)

(define-read-only (get-milestone-details (engagement-id uint) (milestone-number uint))
    (map-get? engagement-milestones { engagement-id: engagement-id, milestone-number: milestone-number })
)

(define-read-only (get-rating-details (provider-address principal) (rating-block uint))
    (map-get? provider-ratings { provider-address: provider-address, rating-block: rating-block })
)

;; Private helper functions for internal operations

;; Update or initialize provider profile metrics
(define-private (update-provider-profile (provider-address principal))
    (match (get-provider-profile provider-address)
        existing-profile
        (map-set provider-profiles
            { provider-address: provider-address }
            (merge existing-profile {
                total-engagements: (+ (get total-engagements existing-profile) u1)
            })
        )
        (map-set provider-profiles
            { provider-address: provider-address }
            {
                average-rating: u0,
                total-engagements: u1,
                completed-engagements: u0,
                registration-timestamp: block-height,
                total-earnings: u0,
                verification-status: false
            }
        )
    )
)

;; Update or initialize client profile metrics
(define-private (update-client-profile (client-address principal))
    (match (get-client-profile client-address)
        existing-profile
        (map-set client-profiles
            { client-address: client-address }
            (merge existing-profile {
                total-engagements: (+ (get total-engagements existing-profile) u1)
            })
        )
        (map-set client-profiles
            { client-address: client-address }
            {
                total-engagements: u1,
                registration-timestamp: block-height,
                total-spent: u0,
                reliability-score: u0,
                payment-rating: u5
            }
        )
    )
)

;; Increment provider completion statistics
(define-private (update-provider-completion (provider-address principal))
    (match (get-provider-profile provider-address)
        profile-data
        (begin
            (map-set provider-profiles
                { provider-address: provider-address }
                (merge profile-data {
                    completed-engagements: (+ (get completed-engagements profile-data) u1)
                })
            )
            true
        )
        false
    )
)

;; Calculate weighted average for performance ratings
(define-private (calculate-average-rating
    (current-average uint)
    (total-ratings uint)
    (new-rating uint))
    (if (is-eq total-ratings u0)
        new-rating
        (/ (+ (* current-average total-ratings) new-rating) (+ total-ratings u1))
    )
)

;; Calculate platform commission based on engagement value
(define-private (calculate-platform-fee (engagement-value uint))
    (/ (* engagement-value (var-get platform-fee-percentage)) u10000)
)

;; Validation functions for input sanitization

;; Validate principal address format
(define-private (is-valid-principal (address principal))
    (is-ok (principal-destruct? address))
)

;; Validate rating score range
(define-private (is-valid-rating (score uint))
    (and (>= score u1) (<= score u5))
)

;; Validate and sanitize milestone numbers
(define-private (validate-milestone-number (number uint))
    (if (and (> number u0) (<= number u1000))
        number
        u0
    )
)