;; Espresso Scale Manager
;; Manages horizontal scaling of microservices based on coffee shot consumption
;; Each shot of espresso triggers scaling rules for registered services

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-service-not-found (err u101))
(define-constant err-service-exists (err u102))
(define-constant err-invalid-shots (err u103))
(define-constant err-max-capacity (err u104))
(define-constant err-no-instances (err u105))
(define-constant err-invalid-threshold (err u106))
(define-constant err-service-inactive (err u107))

;; Shot type constants
(define-constant shot-single u1)
(define-constant shot-double u2)
(define-constant shot-triple u3)

;; Maximum instances per service
(define-constant max-instances u100)

;; Data Variables
(define-data-var total-services uint u0)
(define-data-var total-scaling-events uint u0)
(define-data-var total-active-instances uint u0)

;; Data Maps

;; Service registry: stores service metadata and current state
(define-map services
  { service-name: (string-ascii 50) }
  {
    description: (string-ascii 200),
    current-instances: uint,
    shot-threshold: uint,
    max-capacity: uint,
    total-shots-consumed: uint,
    is-active: bool,
    registered-at: uint,
    last-scaled-at: uint,
    owner: principal
  }
)

;; Scaling history: tracks all scaling events
(define-map scaling-events
  { event-id: uint }
  {
    service-name: (string-ascii 50),
    shots: uint,
    instances-before: uint,
    instances-after: uint,
    timestamp: uint,
    triggered-by: principal
  }
)

;; Service ownership for authorization
(define-map service-owners
  { service-name: (string-ascii 50), owner: principal }
  { authorized: bool }
)

;; Private Functions

;; Calculate scaling factor based on shot type
(define-private (calculate-scale-factor (shots uint))
  (if (is-eq shots shot-triple)
    u3
    (if (is-eq shots shot-double)
      u2
      u1
    )
  )
)

;; Validate shot count
(define-private (is-valid-shot-count (shots uint))
  (and (>= shots shot-single) (<= shots shot-triple))
)

;; Check if service exists
(define-private (service-exists (service-name (string-ascii 50)))
  (is-some (map-get? services { service-name: service-name }))
)

;; Public Functions

;; Register a new service for scaling management
(define-public (register-service 
    (service-name (string-ascii 50))
    (description (string-ascii 200))
    (shot-threshold uint)
  )
  (let
    (
      (caller tx-sender)
    )
    ;; Validate inputs
    (asserts! (not (service-exists service-name)) err-service-exists)
    (asserts! (> shot-threshold u0) err-invalid-threshold)
    
    ;; Register the service
    (map-set services
      { service-name: service-name }
      {
        description: description,
        current-instances: u1,
        shot-threshold: shot-threshold,
        max-capacity: max-instances,
        total-shots-consumed: u0,
        is-active: true,
        registered-at: burn-block-height,
        last-scaled-at: burn-block-height,
        owner: caller
      }
    )
    
    ;; Set service ownership
    (map-set service-owners
      { service-name: service-name, owner: caller }
      { authorized: true }
    )
    
    ;; Update counters
    (var-set total-services (+ (var-get total-services) u1))
    (var-set total-active-instances (+ (var-get total-active-instances) u1))
    
    (ok true)
  )
)

;; Trigger scaling based on espresso shots consumed
(define-public (trigger-scaling 
    (service-name (string-ascii 50))
    (shots uint)
  )
  (let
    (
      (service (unwrap! (map-get? services { service-name: service-name }) err-service-not-found))
      (current-instances (get current-instances service))
      (scale-factor (calculate-scale-factor shots))
      (new-instances (+ current-instances scale-factor))
      (event-id (var-get total-scaling-events))
    )
    ;; Validations
    (asserts! (is-valid-shot-count shots) err-invalid-shots)
    (asserts! (get is-active service) err-service-inactive)
    (asserts! (<= new-instances (get max-capacity service)) err-max-capacity)
    
    ;; Update service state
    (map-set services
      { service-name: service-name }
      (merge service {
        current-instances: new-instances,
        total-shots-consumed: (+ (get total-shots-consumed service) shots),
        last-scaled-at: burn-block-height
      })
    )
    
    ;; Record scaling event
    (map-set scaling-events
      { event-id: event-id }
      {
        service-name: service-name,
        shots: shots,
        instances-before: current-instances,
        instances-after: new-instances,
        timestamp: burn-block-height,
        triggered-by: tx-sender
      }
    )
    
    ;; Update global counters
    (var-set total-scaling-events (+ event-id u1))
    (var-set total-active-instances 
      (+ (var-get total-active-instances) scale-factor))
    
    (ok new-instances)
  )
)

;; Scale down service (caffeine wearing off)
(define-public (scale-down-service 
    (service-name (string-ascii 50))
    (instances-to-remove uint)
  )
  (let
    (
      (service (unwrap! (map-get? services { service-name: service-name }) err-service-not-found))
      (current-instances (get current-instances service))
      (new-instances (if (>= current-instances instances-to-remove)
                        (- current-instances instances-to-remove)
                        u1))
      (event-id (var-get total-scaling-events))
    )
    ;; Validations
    (asserts! (get is-active service) err-service-inactive)
    (asserts! (> current-instances u1) err-no-instances)
    (asserts! (or (is-eq tx-sender (get owner service)) 
                  (is-eq tx-sender contract-owner)) err-owner-only)
    
    ;; Update service
    (map-set services
      { service-name: service-name }
      (merge service {
        current-instances: new-instances,
        last-scaled-at: burn-block-height
      })
    )
    
    ;; Record scaling event (with 0 shots for scale-down)
    (map-set scaling-events
      { event-id: event-id }
      {
        service-name: service-name,
        shots: u0,
        instances-before: current-instances,
        instances-after: new-instances,
        timestamp: burn-block-height,
        triggered-by: tx-sender
      }
    )
    
    ;; Update counters
    (var-set total-scaling-events (+ event-id u1))
    (var-set total-active-instances 
      (- (var-get total-active-instances) (- current-instances new-instances)))
    
    (ok new-instances)
  )
)

;; Deactivate a service
(define-public (deactivate-service (service-name (string-ascii 50)))
  (let
    (
      (service (unwrap! (map-get? services { service-name: service-name }) err-service-not-found))
    )
    (asserts! (or (is-eq tx-sender (get owner service)) 
                  (is-eq tx-sender contract-owner)) err-owner-only)
    
    (map-set services
      { service-name: service-name }
      (merge service { is-active: false })
    )
    
    (ok true)
  )
)

;; Reactivate a service
(define-public (reactivate-service (service-name (string-ascii 50)))
  (let
    (
      (service (unwrap! (map-get? services { service-name: service-name }) err-service-not-found))
    )
    (asserts! (or (is-eq tx-sender (get owner service)) 
                  (is-eq tx-sender contract-owner)) err-owner-only)
    
    (map-set services
      { service-name: service-name }
      (merge service { is-active: true })
    )
    
    (ok true)
  )
)

;; Update service max capacity
(define-public (update-max-capacity 
    (service-name (string-ascii 50))
    (new-capacity uint)
  )
  (let
    (
      (service (unwrap! (map-get? services { service-name: service-name }) err-service-not-found))
    )
    (asserts! (or (is-eq tx-sender (get owner service)) 
                  (is-eq tx-sender contract-owner)) err-owner-only)
    (asserts! (<= new-capacity max-instances) err-max-capacity)
    
    (map-set services
      { service-name: service-name }
      (merge service { max-capacity: new-capacity })
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get service information
(define-read-only (get-service-info (service-name (string-ascii 50)))
  (ok (map-get? services { service-name: service-name }))
)

;; Get scaling event details
(define-read-only (get-scaling-event (event-id uint))
  (ok (map-get? scaling-events { event-id: event-id }))
)

;; Get total number of services
(define-read-only (get-total-services)
  (ok (var-get total-services))
)

;; Get total scaling events
(define-read-only (get-total-scaling-events)
  (ok (var-get total-scaling-events))
)

;; Get total active instances across all services
(define-read-only (get-total-active-instances)
  (ok (var-get total-active-instances))
)

;; Check if service is active
(define-read-only (is-service-active (service-name (string-ascii 50)))
  (match (map-get? services { service-name: service-name })
    service (ok (get is-active service))
    (ok false)
  )
)

;; Get current instance count for a service
(define-read-only (get-instance-count (service-name (string-ascii 50)))
  (match (map-get? services { service-name: service-name })
    service (ok (get current-instances service))
    err-service-not-found
  )
)

;; title: espresso-scale-manager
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

