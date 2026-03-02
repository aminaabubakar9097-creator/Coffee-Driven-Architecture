;; Latte Art Observability
;; Traces milk foam patterns to infer system health and reliability
;; Analyzes pattern complexity, stability, and temperature for predictive insights

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-pattern-not-found (err u201))
(define-constant err-pattern-exists (err u202))
(define-constant err-invalid-complexity (err u203))
(define-constant err-invalid-stability (err u204))
(define-constant err-invalid-temperature (err u205))
(define-constant err-pattern-inactive (err u206))
(define-constant err-insufficient-data (err u207))

;; Pattern quality thresholds (0-100 scale)
(define-constant excellent-threshold u90)
(define-constant good-threshold u75)
(define-constant fair-threshold u60)
(define-constant poor-threshold u40)

;; Temperature ranges (Fahrenheit)
(define-constant temp-optimal-min u150)
(define-constant temp-optimal-max u170)
(define-constant temp-warning-min u140)
(define-constant temp-warning-max u180)

;; Data Variables
(define-data-var total-patterns uint u0)
(define-data-var total-observations uint u0)
(define-data-var system-health-score uint u100)
(define-data-var last-health-update uint u0)

;; Data Maps

;; Pattern registry: stores pattern metadata and metrics
(define-map patterns
  { pattern-name: (string-ascii 50) }
  {
    description: (string-ascii 200),
    complexity-score: uint,
    stability-score: uint,
    last-temperature: uint,
    observation-count: uint,
    is-active: bool,
    registered-at: uint,
    last-observed-at: uint,
    observer: principal
  }
)

;; Observation history: tracks all pattern observations
(define-map observations
  { observation-id: uint }
  {
    pattern-name: (string-ascii 50),
    complexity: uint,
    stability: uint,
    temperature: uint,
    health-indicator: (string-ascii 20),
    timestamp: uint,
    recorded-by: principal
  }
)

;; Health status tracking
(define-map health-snapshots
  { snapshot-id: uint }
  {
    overall-score: uint,
    active-patterns: uint,
    average-complexity: uint,
    average-stability: uint,
    timestamp: uint
  }
)

;; Pattern alerts
(define-map pattern-alerts
  { pattern-name: (string-ascii 50) }
  {
    alert-level: (string-ascii 20),
    reason: (string-ascii 100),
    triggered-at: uint
  }
)

;; Private Functions

;; Determine health indicator based on pattern metrics
(define-private (calculate-health-indicator 
    (complexity uint)
    (stability uint)
    (temperature uint)
  )
  (let
    (
      (avg-score (/ (+ complexity stability) u2))
      (temp-in-range (and (>= temperature temp-optimal-min) 
                          (<= temperature temp-optimal-max)))
    )
    (if (and (>= avg-score excellent-threshold) temp-in-range)
      "excellent"
      (if (>= avg-score good-threshold)
        "good"
        (if (>= avg-score fair-threshold)
          "fair"
          (if (>= avg-score poor-threshold)
            "poor"
            "critical"
          )
        )
      )
    )
  )
)

;; Validate metric ranges (0-100)
(define-private (is-valid-metric (value uint))
  (and (>= value u0) (<= value u100))
)

;; Validate temperature range
(define-private (is-valid-temperature (temp uint))
  (and (>= temp u100) (<= temp u212))
)

;; Check if pattern exists
(define-private (pattern-exists (pattern-name (string-ascii 50)))
  (is-some (map-get? patterns { pattern-name: pattern-name }))
)

;; Calculate system health based on recent observations
(define-private (update-system-health (new-complexity uint) (new-stability uint))
  (let
    (
      (current-health (var-get system-health-score))
      (new-health (/ (+ (+ new-complexity new-stability) current-health) u3))
    )
    (var-set system-health-score new-health)
    (var-set last-health-update burn-block-height)
    new-health
  )
)

;; Public Functions

;; Register a new pattern for tracking
(define-public (register-pattern
    (pattern-name (string-ascii 50))
    (description (string-ascii 200))
  )
  (let
    (
      (caller tx-sender)
    )
    ;; Validate
    (asserts! (not (pattern-exists pattern-name)) err-pattern-exists)
    
    ;; Register pattern
    (map-set patterns
      { pattern-name: pattern-name }
      {
        description: description,
        complexity-score: u50,
        stability-score: u50,
        last-temperature: u160,
        observation-count: u0,
        is-active: true,
        registered-at: burn-block-height,
        last-observed-at: burn-block-height,
        observer: caller
      }
    )
    
    ;; Update counter
    (var-set total-patterns (+ (var-get total-patterns) u1))
    
    (ok true)
  )
)

;; Record a pattern observation
(define-public (record-pattern
    (pattern-name (string-ascii 50))
    (complexity uint)
    (stability uint)
    (temperature uint)
  )
  (let
    (
      (pattern (unwrap! (map-get? patterns { pattern-name: pattern-name }) err-pattern-not-found))
      (observation-id (var-get total-observations))
      (health-indicator (calculate-health-indicator complexity stability temperature))
    )
    ;; Validations
    (asserts! (is-valid-metric complexity) err-invalid-complexity)
    (asserts! (is-valid-metric stability) err-invalid-stability)
    (asserts! (is-valid-temperature temperature) err-invalid-temperature)
    (asserts! (get is-active pattern) err-pattern-inactive)
    
    ;; Update pattern metrics
    (map-set patterns
      { pattern-name: pattern-name }
      (merge pattern {
        complexity-score: complexity,
        stability-score: stability,
        last-temperature: temperature,
        observation-count: (+ (get observation-count pattern) u1),
        last-observed-at: burn-block-height
      })
    )
    
    ;; Record observation
    (map-set observations
      { observation-id: observation-id }
      {
        pattern-name: pattern-name,
        complexity: complexity,
        stability: stability,
        temperature: temperature,
        health-indicator: health-indicator,
        timestamp: burn-block-height,
        recorded-by: tx-sender
      }
    )
    
    ;; Update system health
    (update-system-health complexity stability)
    
    ;; Check for alerts
    (if (or (< complexity poor-threshold)
            (< stability poor-threshold)
            (or (< temperature temp-warning-min)
                (> temperature temp-warning-max)))
      (map-set pattern-alerts
        { pattern-name: pattern-name }
        {
          alert-level: "warning",
          reason: "Low quality metrics or temperature out of range",
          triggered-at: burn-block-height
        }
      )
      true
    )
    
    ;; Update counters
    (var-set total-observations (+ observation-id u1))
    
    (ok observation-id)
  )
)

;; Deactivate a pattern
(define-public (deactivate-pattern (pattern-name (string-ascii 50)))
  (let
    (
      (pattern (unwrap! (map-get? patterns { pattern-name: pattern-name }) err-pattern-not-found))
    )
    (asserts! (or (is-eq tx-sender (get observer pattern))
                  (is-eq tx-sender contract-owner)) err-owner-only)
    
    (map-set patterns
      { pattern-name: pattern-name }
      (merge pattern { is-active: false })
    )
    
    (ok true)
  )
)

;; Reactivate a pattern
(define-public (reactivate-pattern (pattern-name (string-ascii 50)))
  (let
    (
      (pattern (unwrap! (map-get? patterns { pattern-name: pattern-name }) err-pattern-not-found))
    )
    (asserts! (or (is-eq tx-sender (get observer pattern))
                  (is-eq tx-sender contract-owner)) err-owner-only)
    
    (map-set patterns
      { pattern-name: pattern-name }
      (merge pattern { is-active: true })
    )
    
    (ok true)
  )
)

;; Clear pattern alert
(define-public (clear-alert (pattern-name (string-ascii 50)))
  (let
    (
      (pattern (unwrap! (map-get? patterns { pattern-name: pattern-name }) err-pattern-not-found))
    )
    (asserts! (or (is-eq tx-sender (get observer pattern))
                  (is-eq tx-sender contract-owner)) err-owner-only)
    
    (map-delete pattern-alerts { pattern-name: pattern-name })
    
    (ok true)
  )
)

;; Create health snapshot
(define-public (create-health-snapshot)
  (let
    (
      (snapshot-id (var-get total-observations))
      (current-health (var-get system-health-score))
      (current-patterns (var-get total-patterns))
    )
    (map-set health-snapshots
      { snapshot-id: snapshot-id }
      {
        overall-score: current-health,
        active-patterns: current-patterns,
        average-complexity: current-health,
        average-stability: current-health,
        timestamp: burn-block-height
      }
    )
    
    (ok snapshot-id)
  )
)

;; Read-only Functions

;; Get pattern information
(define-read-only (get-pattern-info (pattern-name (string-ascii 50)))
  (ok (map-get? patterns { pattern-name: pattern-name }))
)

;; Get observation details
(define-read-only (get-observation (observation-id uint))
  (ok (map-get? observations { observation-id: observation-id }))
)

;; Get pattern alert status
(define-read-only (get-pattern-alert (pattern-name (string-ascii 50)))
  (ok (map-get? pattern-alerts { pattern-name: pattern-name }))
)

;; Get health snapshot
(define-read-only (get-health-snapshot (snapshot-id uint))
  (ok (map-get? health-snapshots { snapshot-id: snapshot-id }))
)

;; Get system health score
(define-read-only (get-system-health)
  (ok (var-get system-health-score))
)

;; Get total patterns
(define-read-only (get-total-patterns)
  (ok (var-get total-patterns))
)

;; Get total observations
(define-read-only (get-total-observations)
  (ok (var-get total-observations))
)

;; Check if pattern is active
(define-read-only (is-pattern-active (pattern-name (string-ascii 50)))
  (match (map-get? patterns { pattern-name: pattern-name })
    pattern (ok (get is-active pattern))
    (ok false)
  )
)

;; Get pattern status (combines metrics into single assessment)
(define-read-only (get-pattern-status (pattern-name (string-ascii 50)))
  (match (map-get? patterns { pattern-name: pattern-name })
    pattern 
      (ok {
        name: pattern-name,
        health: (calculate-health-indicator 
                  (get complexity-score pattern)
                  (get stability-score pattern)
                  (get last-temperature pattern)),
        is-active: (get is-active pattern),
        observations: (get observation-count pattern)
      })
    err-pattern-not-found
  )
)

;; Get last health update block
(define-read-only (get-last-health-update)
  (ok (var-get last-health-update))
)

;; title: latte-art-observability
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

