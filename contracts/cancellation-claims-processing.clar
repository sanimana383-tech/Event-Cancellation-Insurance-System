;; Cancellation Claims Processing Contract
;; Automated event cancellation payouts based on safety thresholds and weather conditions
;; This contract handles insurance policy management and automated claim settlements

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-insufficient-balance (err u204))
(define-constant err-unauthorized (err u205))
(define-constant err-policy-expired (err u206))
(define-constant err-claim-already-processed (err u207))
(define-constant err-conditions-not-met (err u208))
(define-constant err-insufficient-premium (err u209))

;; Policy and claim constants
(define-constant min-premium u500000) ;; 0.5 STX minimum premium
(define-constant max-coverage u100000000) ;; 100 STX maximum coverage
(define-constant base-premium-rate u5) ;; 5% base premium rate
(define-constant high-risk-multiplier u3)
(define-constant medium-risk-multiplier u2)
(define-constant low-risk-multiplier u1)

;; Claim trigger thresholds
(define-constant weather-trigger-threshold u70)
(define-constant safety-trigger-threshold u60)
(define-constant health-trigger-threshold u50)

;; Data Maps
(define-map insurance-policies
  { policy-id: uint }
  {
    event-id: uint,
    policyholder: principal,
    coverage-amount: uint,
    premium-paid: uint,
    policy-start: uint,
    policy-end: uint,
    is-active: bool,
    policy-type: (string-ascii 30),
    created-at: uint
  }
)

(define-map claims
  { claim-id: uint }
  {
    policy-id: uint,
    event-id: uint,
    claimant: principal,
    claim-amount: uint,
    trigger-type: (string-ascii 30),
    trigger-data: (string-ascii 200),
    claim-status: (string-ascii 20),
    filed-at: uint,
    processed-at: (optional uint),
    payout-amount: (optional uint)
  }
)

(define-map policy-triggers
  { policy-id: uint }
  {
    weather-enabled: bool,
    safety-enabled: bool,
    health-enabled: bool,
    custom-conditions: (string-ascii 200)
  }
)

(define-map event-cancellations
  { event-id: uint }
  {
    cancellation-reason: (string-ascii 200),
    cancelled-at: uint,
    official-declaration: bool,
    cancellation-source: (string-ascii 50)
  }
)

(define-map pool-contributions
  { contributor: principal }
  {
    total-contributed: uint,
    rewards-earned: uint,
    last-contribution: uint
  }
)

;; Data Variables
(define-data-var policy-counter uint u0)
(define-data-var claim-counter uint u0)
(define-data-var insurance-pool uint u0)
(define-data-var total-premiums-collected uint u0)
(define-data-var total-claims-paid uint u0)
(define-data-var contract-fee-rate uint u10) ;; 1% contract fee

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (calculate-premium (coverage-amount uint) (risk-level (string-ascii 10)))
  (let (
    (base-premium (/ (* coverage-amount base-premium-rate) u100))
    (risk-multiplier 
      (if (is-eq risk-level "HIGH")
        high-risk-multiplier
        (if (is-eq risk-level "MEDIUM")
          medium-risk-multiplier
          low-risk-multiplier
        )
      )
    )
    (adjusted-premium (* base-premium risk-multiplier))
  )
    (if (< adjusted-premium min-premium)
      min-premium
      adjusted-premium
    )
  )
)

(define-private (is-policy-active (policy-id uint))
  (match (map-get? insurance-policies { policy-id: policy-id })
    policy-data 
      (and 
        (get is-active policy-data)
        (<= stacks-block-height (get policy-end policy-data))
        (>= stacks-block-height (get policy-start policy-data))
      )
    false
  )
)

(define-private (check-trigger-conditions (event-id uint) (trigger-type (string-ascii 30)))
  ;; This would normally integrate with the oracle contract
  ;; For now, we'll use simplified logic
  (if (is-eq trigger-type "WEATHER")
    (>= u75 weather-trigger-threshold) ;; Simulated weather score
    (if (is-eq trigger-type "SAFETY")
      (>= u65 safety-trigger-threshold) ;; Simulated safety score
      (if (is-eq trigger-type "HEALTH")
        (>= u55 health-trigger-threshold) ;; Simulated health score
        false
      )
    )
  )
)

(define-private (calculate-payout (coverage-amount uint) (trigger-severity uint))
  (let (
    (payout-percentage 
      (if (>= trigger-severity u90)
        u100 ;; Full payout for severe conditions
        (if (>= trigger-severity u70)
          u75 ;; 75% payout for moderate conditions
          u50 ;; 50% payout for mild conditions
        )
      )
    )
  )
    (/ (* coverage-amount payout-percentage) u100)
  )
)

(define-private (update-pool-balance (amount uint) (is-addition bool))
  (if is-addition
    (var-set insurance-pool (+ (var-get insurance-pool) amount))
    (var-set insurance-pool (- (var-get insurance-pool) amount))
  )
)

;; Public Functions

;; Purchase insurance policy for an event
(define-public (purchase-policy 
  (event-id uint)
  (coverage-amount uint)
  (policy-duration uint)
  (weather-enabled bool)
  (safety-enabled bool)
  (health-enabled bool)
  (risk-level (string-ascii 10))
  )
  (let (
    (policy-id (+ (var-get policy-counter) u1))
    (premium-amount (calculate-premium coverage-amount risk-level))
    (policy-end (+ stacks-block-height policy-duration))
  )
    (asserts! (> coverage-amount u0) err-invalid-input)
    (asserts! (<= coverage-amount max-coverage) err-invalid-input)
    (asserts! (> policy-duration u0) err-invalid-input)
    
    ;; Transfer premium to contract
    (try! (stx-transfer? premium-amount tx-sender (as-contract tx-sender)))
    
    ;; Create policy record
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        event-id: event-id,
        policyholder: tx-sender,
        coverage-amount: coverage-amount,
        premium-paid: premium-amount,
        policy-start: stacks-block-height,
        policy-end: policy-end,
        is-active: true,
        policy-type: "EVENT_CANCELLATION",
        created-at: stacks-block-height
      }
    )
    
    ;; Set trigger conditions
    (map-set policy-triggers
      { policy-id: policy-id }
      {
        weather-enabled: weather-enabled,
        safety-enabled: safety-enabled,
        health-enabled: health-enabled,
        custom-conditions: ""
      }
    )
    
    ;; Update contract state
    (update-pool-balance premium-amount true)
    (var-set total-premiums-collected (+ (var-get total-premiums-collected) premium-amount))
    (var-set policy-counter policy-id)
    
    (ok policy-id)
  )
)

;; File a claim for event cancellation
(define-public (file-claim 
  (policy-id uint)
  (trigger-type (string-ascii 30))
  (trigger-data (string-ascii 200))
  )
  (let (
    (claim-id (+ (var-get claim-counter) u1))
    (policy-data (unwrap! (map-get? insurance-policies { policy-id: policy-id }) err-not-found))
    (event-id (get event-id policy-data))
  )
    (asserts! (is-eq tx-sender (get policyholder policy-data)) err-unauthorized)
    (asserts! (is-policy-active policy-id) err-policy-expired)
    
    ;; Create claim record
    (map-set claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        event-id: event-id,
        claimant: tx-sender,
        claim-amount: (get coverage-amount policy-data),
        trigger-type: trigger-type,
        trigger-data: trigger-data,
        claim-status: "PENDING",
        filed-at: stacks-block-height,
        processed-at: none,
        payout-amount: none
      }
    )
    
    (var-set claim-counter claim-id)
    (ok claim-id)
  )
)

;; Process a claim automatically based on trigger conditions
(define-public (process-claim (claim-id uint) (trigger-severity uint))
  (let (
    (claim-data (unwrap! (map-get? claims { claim-id: claim-id }) err-not-found))
    (policy-data (unwrap! (map-get? insurance-policies { policy-id: (get policy-id claim-data) }) err-not-found))
    (payout-amount (calculate-payout (get claim-amount claim-data) trigger-severity))
  )
    (asserts! (is-eq (get claim-status claim-data) "PENDING") err-claim-already-processed)
    (asserts! (check-trigger-conditions (get event-id claim-data) (get trigger-type claim-data)) err-conditions-not-met)
    (asserts! (>= (var-get insurance-pool) payout-amount) err-insufficient-balance)
    
    ;; Process payout
    (try! (as-contract (stx-transfer? payout-amount tx-sender (get claimant claim-data))))
    
    ;; Update claim record
    (map-set claims
      { claim-id: claim-id }
      (merge (unwrap-panic (map-get? claims { claim-id: claim-id }))
        {
          claim-status: "APPROVED",
          processed-at: (some stacks-block-height),
          payout-amount: (some payout-amount)
        }
      )
    )
    
    ;; Update contract state
    (update-pool-balance payout-amount false)
    (var-set total-claims-paid (+ (var-get total-claims-paid) payout-amount))
    
    (ok payout-amount)
  )
)

;; Cancel policy and refund remaining premium
(define-public (cancel-policy (policy-id uint))
  (let (
    (policy-data (unwrap! (map-get? insurance-policies { policy-id: policy-id }) err-not-found))
    (remaining-duration (- (get policy-end policy-data) stacks-block-height))
    (total-duration (- (get policy-end policy-data) (get policy-start policy-data)))
    (refund-amount (/ (* (get premium-paid policy-data) remaining-duration) total-duration))
  )
    (asserts! (is-eq tx-sender (get policyholder policy-data)) err-unauthorized)
    (asserts! (get is-active policy-data) err-invalid-input)
    (asserts! (> remaining-duration u0) err-policy-expired)
    
    ;; Process refund
    (try! (as-contract (stx-transfer? refund-amount tx-sender (get policyholder policy-data))))
    
    ;; Deactivate policy
    (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy-data { is-active: false })
    )
    
    ;; Update pool balance
    (update-pool-balance refund-amount false)
    
    (ok refund-amount)
  )
)

;; Add funds to insurance pool (for liquidity providers)
(define-public (contribute-to-pool (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-input)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update contributor record
    (map-set pool-contributions
      { contributor: tx-sender }
      (match (map-get? pool-contributions { contributor: tx-sender })
        existing-contrib
          (merge existing-contrib {
            total-contributed: (+ (get total-contributed existing-contrib) amount),
            last-contribution: stacks-block-height
          })
        {
          total-contributed: amount,
          rewards-earned: u0,
          last-contribution: stacks-block-height
        }
      )
    )
    
    ;; Update pool balance
    (update-pool-balance amount true)
    
    (ok true)
  )
)

;; Read-only functions

;; Get policy details
(define-read-only (get-policy (policy-id uint))
  (map-get? insurance-policies { policy-id: policy-id })
)

;; Get claim details
(define-read-only (get-claim (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

;; Get policy triggers
(define-read-only (get-policy-triggers (policy-id uint))
  (map-get? policy-triggers { policy-id: policy-id })
)

;; Get pool contribution details
(define-read-only (get-pool-contribution (contributor principal))
  (map-get? pool-contributions { contributor: contributor })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-policies: (var-get policy-counter),
    total-claims: (var-get claim-counter),
    insurance-pool-balance: (var-get insurance-pool),
    total-premiums: (var-get total-premiums-collected),
    total-payouts: (var-get total-claims-paid)
  }
)

;; Calculate premium quote
(define-read-only (get-premium-quote (coverage-amount uint) (risk-level (string-ascii 10)))
  (calculate-premium coverage-amount risk-level)
)

;; Check if policy is currently active
(define-read-only (get-policy-status (policy-id uint))
  {
    exists: (is-some (map-get? insurance-policies { policy-id: policy-id })),
    is-active: (is-policy-active policy-id)
  }
)

