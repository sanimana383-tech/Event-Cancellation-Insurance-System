;; Event Risk Oracle Contract
;; Weather, public safety, and health emergency data integration for event risk assessment
;; This contract manages real-time risk data and provides risk scores for events

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-unauthorized (err u105))

;; Risk threshold constants
(define-constant high-risk-threshold u80)
(define-constant medium-risk-threshold u50)
(define-constant low-risk-threshold u20)

;; Weather condition constants
(define-constant severe-weather-score u90)
(define-constant moderate-weather-score u60)
(define-constant normal-weather-score u20)

;; Data Maps
(define-map events 
  { event-id: uint }
  {
    name: (string-ascii 100),
    location: (string-ascii 100),
    event-date: uint,
    event-type: (string-ascii 50),
    organizer: principal,
    is-active: bool,
    created-at: uint
  }
)

(define-map risk-assessments
  { event-id: uint }
  {
    weather-score: uint,
    safety-score: uint,
    health-score: uint,
    overall-risk: uint,
    last-updated: uint,
    status: (string-ascii 20)
  }
)

(define-map weather-data
  { location: (string-ascii 100), timestamp: uint }
  {
    temperature: int,
    humidity: uint,
    wind-speed: uint,
    precipitation: uint,
    visibility: uint,
    weather-type: (string-ascii 30)
  }
)

(define-map safety-alerts
  { location: (string-ascii 100), alert-id: uint }
  {
    alert-type: (string-ascii 50),
    severity-level: uint,
    description: (string-ascii 200),
    is-active: bool,
    issued-at: uint
  }
)

(define-map authorized-oracles
  { oracle-address: principal }
  { is-authorized: bool, oracle-type: (string-ascii 30) }
)

;; Data Variables
(define-data-var event-counter uint u0)
(define-data-var alert-counter uint u0)
(define-data-var oracle-fee uint u1000000) ;; 1 STX in microSTX

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-oracle)
  (default-to false 
    (get is-authorized 
      (map-get? authorized-oracles { oracle-address: tx-sender })
    )
  )
)

(define-private (calculate-weather-risk (temperature int) (wind-speed uint) (precipitation uint))
  (let (
    (temp-risk (if (or (< temperature -10) (> temperature 40)) u30 u0))
    (wind-risk (if (> wind-speed u50) u40 (if (> wind-speed u30) u20 u0)))
    (precip-risk (if (> precipitation u80) u30 (if (> precipitation u50) u15 u0)))
  )
    (+ temp-risk wind-risk precip-risk)
  )
)

(define-private (calculate-overall-risk (weather-score uint) (safety-score uint) (health-score uint))
  (let (
    (weighted-weather (* weather-score u4))
    (weighted-safety (* safety-score u3))
    (weighted-health (* health-score u3))
    (total-weighted (+ weighted-weather weighted-safety weighted-health))
  )
    (/ total-weighted u10)
  )
)

(define-private (get-risk-status (risk-score uint))
  (if (>= risk-score high-risk-threshold)
    "HIGH"
    (if (>= risk-score medium-risk-threshold)
      "MEDIUM"
      "LOW"
    )
  )
)

;; Public Functions

;; Register a new event for risk monitoring
(define-public (register-event 
  (name (string-ascii 100))
  (location (string-ascii 100))
  (event-date uint)
  (event-type (string-ascii 50))
  )
  (let (
    (event-id (+ (var-get event-counter) u1))
  )
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> (len location) u0) err-invalid-input)
    (asserts! (> event-date stacks-block-height) err-invalid-input)
    
    (map-set events
      { event-id: event-id }
      {
        name: name,
        location: location,
        event-date: event-date,
        event-type: event-type,
        organizer: tx-sender,
        is-active: true,
        created-at: stacks-block-height
      }
    )
    
    ;; Initialize risk assessment with default values
    (map-set risk-assessments
      { event-id: event-id }
      {
        weather-score: u0,
        safety-score: u0,
        health-score: u0,
        overall-risk: u0,
        last-updated: stacks-block-height,
        status: "PENDING"
      }
    )
    
    (var-set event-counter event-id)
    (ok event-id)
  )
)

;; Update weather data (only authorized oracles)
(define-public (update-weather-data
  (location (string-ascii 100))
  (temperature int)
  (humidity uint)
  (wind-speed uint)
  (precipitation uint)
  (visibility uint)
  (weather-type (string-ascii 30))
  )
  (begin
    (asserts! (is-authorized-oracle) err-unauthorized)
    
    (map-set weather-data
      { location: location, timestamp: stacks-block-height }
      {
        temperature: temperature,
        humidity: humidity,
        wind-speed: wind-speed,
        precipitation: precipitation,
        visibility: visibility,
        weather-type: weather-type
      }
    )
    (ok true)
  )
)

;; Update risk assessment for an event
(define-public (update-risk-assessment (event-id uint) (weather-score uint) (safety-score uint) (health-score uint))
  (let (
    (event-data (unwrap! (map-get? events { event-id: event-id }) err-not-found))
    (overall-risk (calculate-overall-risk weather-score safety-score health-score))
    (risk-status (get-risk-status overall-risk))
  )
    (asserts! (is-authorized-oracle) err-unauthorized)
    (asserts! (<= weather-score u100) err-invalid-input)
    (asserts! (<= safety-score u100) err-invalid-input)
    (asserts! (<= health-score u100) err-invalid-input)
    
    (map-set risk-assessments
      { event-id: event-id }
      {
        weather-score: weather-score,
        safety-score: safety-score,
        health-score: health-score,
        overall-risk: overall-risk,
        last-updated: stacks-block-height,
        status: risk-status
      }
    )
    (ok overall-risk)
  )
)

;; Add safety alert for a location
(define-public (add-safety-alert
  (location (string-ascii 100))
  (alert-type (string-ascii 50))
  (severity-level uint)
  (description (string-ascii 200))
  )
  (let (
    (alert-id (+ (var-get alert-counter) u1))
  )
    (asserts! (is-authorized-oracle) err-unauthorized)
    (asserts! (<= severity-level u10) err-invalid-input)
    
    (map-set safety-alerts
      { location: location, alert-id: alert-id }
      {
        alert-type: alert-type,
        severity-level: severity-level,
        description: description,
        is-active: true,
        issued-at: stacks-block-height
      }
    )
    
    (var-set alert-counter alert-id)
    (ok alert-id)
  )
)

;; Authorize an oracle (only contract owner)
(define-public (authorize-oracle (oracle-address principal) (oracle-type (string-ascii 30)))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-oracles
      { oracle-address: oracle-address }
      { is-authorized: true, oracle-type: oracle-type }
    )
    (ok true)
  )
)

;; Revoke oracle authorization (only contract owner)
(define-public (revoke-oracle (oracle-address principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-oracles
      { oracle-address: oracle-address }
      { is-authorized: false, oracle-type: "" }
    )
    (ok true)
  )
)

;; Get event details
(define-read-only (get-event (event-id uint))
  (map-get? events { event-id: event-id })
)

;; Get risk assessment
(define-read-only (get-risk-assessment (event-id uint))
  (map-get? risk-assessments { event-id: event-id })
)

;; Get weather data
(define-read-only (get-weather-data (location (string-ascii 100)) (timestamp uint))
  (map-get? weather-data { location: location, timestamp: timestamp })
)

;; Get safety alert
(define-read-only (get-safety-alert (location (string-ascii 100)) (alert-id uint))
  (map-get? safety-alerts { location: location, alert-id: alert-id })
)

;; Check if oracle is authorized
(define-read-only (is-oracle-authorized (oracle-address principal))
  (default-to false 
    (get is-authorized 
      (map-get? authorized-oracles { oracle-address: oracle-address })
    )
  )
)

;; Get current event counter
(define-read-only (get-event-counter)
  (var-get event-counter)
)

;; Get current alert counter
(define-read-only (get-alert-counter)
  (var-get alert-counter)
)

