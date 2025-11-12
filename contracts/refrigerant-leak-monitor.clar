;; Commercial Refrigeration Leak Detection Monitoring - Refrigerant Leak Monitor Contract
;; Track refrigerant inventory, detect system leaks, document repairs, 
;; ensure recovery procedures, and maintain EPA compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-system-not-found (err u102))
(define-constant err-leak-not-found (err u103))
(define-constant err-repair-not-found (err u104))
(define-constant err-technician-not-certified (err u105))
(define-constant err-invalid-quantity (err u106))
(define-constant err-already-exists (err u107))
(define-constant err-invalid-leak-rate (err u108))

;; Leak severity levels
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-major u3)
(define-constant severity-critical u4)

;; EPA leak rate threshold (35% for commercial refrigeration)
(define-constant epa-threshold-percentage u35)

;; Refrigerant types
(define-constant r22 "R-22")
(define-constant r404a "R-404A")
(define-constant r410a "R-410A")
(define-constant r134a "R-134a")

;; Data Variables
(define-data-var next-system-id uint u1)
(define-data-var next-leak-id uint u1)
(define-data-var next-repair-id uint u1)
(define-data-var next-inventory-id uint u1)

;; Data Maps

;; Certified technician registry
(define-map certified-technicians
  principal
  {
    name: (string-ascii 100),
    certification-number: (string-ascii 50),
    certification-expiry: uint,
    active: bool,
    registered-at: uint
  }
)

;; Facility managers
(define-map facility-managers
  principal
  {
    facility-name: (string-ascii 200),
    active: bool,
    registered-at: uint
  }
)

;; Refrigeration systems
(define-map refrigeration-systems
  uint ;; system-id
  {
    facility-manager: principal,
    system-name: (string-ascii 100),
    refrigerant-type: (string-ascii 20),
    full-charge-lbs: uint,
    current-charge-lbs: uint,
    installation-date: uint,
    last-inspection: uint,
    active: bool,
    total-leaks: uint
  }
)

;; Refrigerant inventory
(define-map refrigerant-inventory
  uint ;; inventory-id
  {
    system-id: uint,
    refrigerant-type: (string-ascii 20),
    quantity-lbs: uint,
    purchase-date: uint,
    supplier: (string-ascii 100),
    lot-number: (string-ascii 50),
    recorded-by: principal
  }
)

;; Leak incidents
(define-map leak-incidents
  uint ;; leak-id
  {
    system-id: uint,
    detection-date: uint,
    detected-by: principal,
    leak-location: (string-ascii 200),
    estimated-loss-lbs: uint,
    leak-rate-percentage: uint,
    severity: uint,
    detection-method: (string-ascii 100),
    repaired: bool,
    repair-id: (optional uint)
  }
)

;; Repair records
(define-map repair-records
  uint ;; repair-id
  {
    leak-id: uint,
    system-id: uint,
    repair-date: uint,
    technician: principal,
    repair-description: (string-utf8 500),
    parts-replaced: (string-ascii 200),
    refrigerant-added-lbs: uint,
    verification-test: bool,
    cost: uint,
    completion-verified: bool
  }
)

;; Recovery records
(define-map recovery-records
  { system-id: uint, recovery-date: uint }
  {
    technician: principal,
    refrigerant-type: (string-ascii 20),
    recovered-quantity-lbs: uint,
    disposal-method: (string-ascii 100),
    reclamation-facility: (string-ascii 200),
    certificate-number: (string-ascii 50)
  }
)

;; System leak history
(define-map system-leak-history
  { system-id: uint, leak-index: uint }
  uint ;; leak-id
)

;; Compliance tracking
(define-map compliance-status
  uint ;; system-id
  {
    annual-leak-rate: uint,
    exceeds-threshold: bool,
    last-compliance-check: uint,
    repair-deadline: (optional uint),
    compliant: bool
  }
)

;; Read-only functions

(define-read-only (get-system (system-id uint))
  (map-get? refrigeration-systems system-id)
)

(define-read-only (get-leak-incident (leak-id uint))
  (map-get? leak-incidents leak-id)
)

(define-read-only (get-repair-record (repair-id uint))
  (map-get? repair-records repair-id)
)

(define-read-only (get-technician (technician principal))
  (map-get? certified-technicians technician)
)

(define-read-only (get-facility-manager (manager principal))
  (map-get? facility-managers manager)
)

(define-read-only (is-certified-technician (technician principal))
  (match (map-get? certified-technicians technician)
    tech-data (and (get active tech-data) (> (get certification-expiry tech-data) block-height))
    false
  )
)

(define-read-only (is-authorized-manager (manager principal))
  (match (map-get? facility-managers manager)
    manager-data (get active manager-data)
    false
  )
)

(define-read-only (get-compliance-status (system-id uint))
  (map-get? compliance-status system-id)
)

(define-read-only (get-system-leak (system-id uint) (leak-index uint))
  (map-get? system-leak-history { system-id: system-id, leak-index: leak-index })
)

(define-read-only (calculate-leak-rate (full-charge uint) (leak-amount uint))
  (if (> full-charge u0)
    (/ (* leak-amount u100) full-charge)
    u0
  )
)

(define-read-only (exceeds-epa-threshold (leak-rate uint))
  (>= leak-rate epa-threshold-percentage)
)

(define-read-only (get-recovery-record (system-id uint) (recovery-date uint))
  (map-get? recovery-records { system-id: system-id, recovery-date: recovery-date })
)

;; Public functions

;; Register certified technician
(define-public (register-technician 
  (technician principal) 
  (name (string-ascii 100)) 
  (cert-number (string-ascii 50))
  (cert-expiry uint)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? certified-technicians technician)) err-already-exists)
    (ok (map-set certified-technicians technician {
      name: name,
      certification-number: cert-number,
      certification-expiry: cert-expiry,
      active: true,
      registered-at: block-height
    }))
  )
)

;; Register facility manager
(define-public (register-facility-manager (manager principal) (facility-name (string-ascii 200)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? facility-managers manager)) err-already-exists)
    (ok (map-set facility-managers manager {
      facility-name: facility-name,
      active: true,
      registered-at: block-height
    }))
  )
)

;; Register refrigeration system
(define-public (register-refrigeration-system
  (system-name (string-ascii 100))
  (refrigerant-type (string-ascii 20))
  (full-charge-lbs uint)
  (installation-date uint)
)
  (let
    (
      (system-id (var-get next-system-id))
    )
    (asserts! (is-authorized-manager tx-sender) err-not-authorized)
    (asserts! (> full-charge-lbs u0) err-invalid-quantity)
    
    (map-set refrigeration-systems system-id {
      facility-manager: tx-sender,
      system-name: system-name,
      refrigerant-type: refrigerant-type,
      full-charge-lbs: full-charge-lbs,
      current-charge-lbs: full-charge-lbs,
      installation-date: installation-date,
      last-inspection: block-height,
      active: true,
      total-leaks: u0
    })
    
    ;; Initialize compliance status
    (map-set compliance-status system-id {
      annual-leak-rate: u0,
      exceeds-threshold: false,
      last-compliance-check: block-height,
      repair-deadline: none,
      compliant: true
    })
    
    (var-set next-system-id (+ system-id u1))
    (ok system-id)
  )
)

;; Document leak incident
(define-public (document-leak-incident
  (system-id uint)
  (leak-location (string-ascii 200))
  (estimated-loss-lbs uint)
  (detection-method (string-ascii 100))
)
  (let
    (
      (leak-id (var-get next-leak-id))
      (system (unwrap! (map-get? refrigeration-systems system-id) err-system-not-found))
      (leak-rate (calculate-leak-rate (get full-charge-lbs system) estimated-loss-lbs))
      (severity (if (>= leak-rate u50) severity-critical
                  (if (>= leak-rate u35) severity-major
                    (if (>= leak-rate u20) severity-moderate
                      severity-minor))))
    )
    (asserts! (or (is-authorized-manager tx-sender) (is-certified-technician tx-sender)) err-not-authorized)
    (asserts! (> estimated-loss-lbs u0) err-invalid-quantity)
    
    ;; Update system
    (map-set refrigeration-systems system-id
      (merge system {
        current-charge-lbs: (if (>= (get current-charge-lbs system) estimated-loss-lbs)
                              (- (get current-charge-lbs system) estimated-loss-lbs)
                              u0),
        last-inspection: block-height,
        total-leaks: (+ (get total-leaks system) u1)
      })
    )
    
    ;; Document leak
    (map-set leak-incidents leak-id {
      system-id: system-id,
      detection-date: block-height,
      detected-by: tx-sender,
      leak-location: leak-location,
      estimated-loss-lbs: estimated-loss-lbs,
      leak-rate-percentage: leak-rate,
      severity: severity,
      detection-method: detection-method,
      repaired: false,
      repair-id: none
    })
    
    ;; Link leak to system
    (map-set system-leak-history
      { system-id: system-id, leak-index: (get total-leaks system) }
      leak-id
    )
    
    ;; Update compliance status if threshold exceeded
    (if (exceeds-epa-threshold leak-rate)
      (map-set compliance-status system-id
        (merge (default-to 
          { annual-leak-rate: u0, exceeds-threshold: false, last-compliance-check: block-height, 
            repair-deadline: none, compliant: true }
          (map-get? compliance-status system-id))
          {
            annual-leak-rate: leak-rate,
            exceeds-threshold: true,
            repair-deadline: (some (+ block-height u2160)), ;; 30 days approximation
            compliant: false
          }
        )
      )
      true
    )
    
    (var-set next-leak-id (+ leak-id u1))
    (ok leak-id)
  )
)

;; Document repair
(define-public (document-repair
  (leak-id uint)
  (repair-description (string-utf8 500))
  (parts-replaced (string-ascii 200))
  (refrigerant-added-lbs uint)
  (cost uint)
)
  (let
    (
      (repair-id (var-get next-repair-id))
      (leak (unwrap! (map-get? leak-incidents leak-id) err-leak-not-found))
      (system-id (get system-id leak))
      (system (unwrap! (map-get? refrigeration-systems system-id) err-system-not-found))
    )
    (asserts! (is-certified-technician tx-sender) err-technician-not-certified)
    (asserts! (not (get repaired leak)) err-already-exists)
    
    ;; Update system charge
    (map-set refrigeration-systems system-id
      (merge system {
        current-charge-lbs: (+ (get current-charge-lbs system) refrigerant-added-lbs)
      })
    )
    
    ;; Document repair
    (map-set repair-records repair-id {
      leak-id: leak-id,
      system-id: system-id,
      repair-date: block-height,
      technician: tx-sender,
      repair-description: repair-description,
      parts-replaced: parts-replaced,
      refrigerant-added-lbs: refrigerant-added-lbs,
      verification-test: true,
      cost: cost,
      completion-verified: true
    })
    
    ;; Update leak status
    (map-set leak-incidents leak-id
      (merge leak {
        repaired: true,
        repair-id: (some repair-id)
      })
    )
    
    (var-set next-repair-id (+ repair-id u1))
    (ok repair-id)
  )
)

;; Add refrigerant inventory
(define-public (add-refrigerant-inventory
  (system-id uint)
  (refrigerant-type (string-ascii 20))
  (quantity-lbs uint)
  (supplier (string-ascii 100))
  (lot-number (string-ascii 50))
)
  (let
    (
      (inventory-id (var-get next-inventory-id))
    )
    (asserts! (or (is-authorized-manager tx-sender) (is-certified-technician tx-sender)) err-not-authorized)
    (asserts! (is-some (map-get? refrigeration-systems system-id)) err-system-not-found)
    (asserts! (> quantity-lbs u0) err-invalid-quantity)
    
    (map-set refrigerant-inventory inventory-id {
      system-id: system-id,
      refrigerant-type: refrigerant-type,
      quantity-lbs: quantity-lbs,
      purchase-date: block-height,
      supplier: supplier,
      lot-number: lot-number,
      recorded-by: tx-sender
    })
    
    (var-set next-inventory-id (+ inventory-id u1))
    (ok inventory-id)
  )
)

;; Document refrigerant recovery
(define-public (document-recovery
  (system-id uint)
  (refrigerant-type (string-ascii 20))
  (recovered-quantity-lbs uint)
  (disposal-method (string-ascii 100))
  (reclamation-facility (string-ascii 200))
  (certificate-number (string-ascii 50))
)
  (begin
    (asserts! (is-certified-technician tx-sender) err-technician-not-certified)
    (asserts! (is-some (map-get? refrigeration-systems system-id)) err-system-not-found)
    (asserts! (> recovered-quantity-lbs u0) err-invalid-quantity)
    
    (ok (map-set recovery-records
      { system-id: system-id, recovery-date: block-height }
      {
        technician: tx-sender,
        refrigerant-type: refrigerant-type,
        recovered-quantity-lbs: recovered-quantity-lbs,
        disposal-method: disposal-method,
        reclamation-facility: reclamation-facility,
        certificate-number: certificate-number
      }
    ))
  )
)

;; Update compliance status
(define-public (update-compliance-status (system-id uint) (annual-leak-rate uint))
  (begin
    (asserts! (or (is-eq tx-sender contract-owner) (is-authorized-manager tx-sender)) err-not-authorized)
    (asserts! (is-some (map-get? refrigeration-systems system-id)) err-system-not-found)
    
    (ok (map-set compliance-status system-id {
      annual-leak-rate: annual-leak-rate,
      exceeds-threshold: (exceeds-epa-threshold annual-leak-rate),
      last-compliance-check: block-height,
      repair-deadline: (if (exceeds-epa-threshold annual-leak-rate)
                         (some (+ block-height u2160))
                         none),
      compliant: (not (exceeds-epa-threshold annual-leak-rate))
    }))
  )
)

;; Deactivate system
(define-public (deactivate-system (system-id uint))
  (begin
    (asserts! (is-authorized-manager tx-sender) err-not-authorized)
    (match (map-get? refrigeration-systems system-id)
      system-data
        (begin
          (asserts! (is-eq (get facility-manager system-data) tx-sender) err-not-authorized)
          (ok (map-set refrigeration-systems system-id
            (merge system-data { active: false })
          ))
        )
      err-system-not-found
    )
  )
)


;; title: refrigerant-leak-monitor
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

