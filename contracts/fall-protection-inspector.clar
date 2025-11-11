;; Fall Protection Inspector Contract
;; Manages inspection, defect documentation, and equipment lifecycle tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-equipment-not-found (err u101))
(define-constant err-inspector-not-found (err u102))
(define-constant err-inspection-not-found (err u103))
(define-constant err-equipment-quarantined (err u104))
(define-constant err-inspector-not-certified (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-already-exists (err u107))
(define-constant err-defect-not-found (err u108))

;; Equipment status constants
(define-constant status-active u1)
(define-constant status-quarantined u2)
(define-constant status-retired u3)
(define-constant status-under-repair u4)

;; Defect severity constants
(define-constant severity-minor u1)
(define-constant severity-major u2)
(define-constant severity-critical u3)

;; Inspection type constants
(define-constant inspection-routine u1)
(define-constant inspection-incident u2)
(define-constant inspection-pre-use u3)

;; Data Variables
(define-data-var equipment-id-nonce uint u0)
(define-data-var inspector-id-nonce uint u0)
(define-data-var inspection-id-nonce uint u0)
(define-data-var defect-id-nonce uint u0)

;; Data Maps

;; Equipment Registry
(define-map equipment
  { equipment-id: uint }
  {
    equipment-type: (string-ascii 50),
    manufacturer: (string-ascii 100),
    model: (string-ascii 100),
    serial-number: (string-ascii 100),
    installation-date: uint,
    max-load-capacity: uint,
    status: uint,
    last-inspection-date: uint,
    next-inspection-due: uint,
    registered-by: principal,
    registration-date: uint
  }
)

;; Inspector Registry
(define-map inspectors
  { inspector-id: uint }
  {
    inspector-address: principal,
    name: (string-ascii 100),
    certification-number: (string-ascii 50),
    certification-expiry: uint,
    is-certified: bool,
    inspections-completed: uint,
    registered-date: uint
  }
)

;; Inspector address lookup
(define-map inspector-address-lookup
  { inspector-address: principal }
  { inspector-id: uint }
)

;; Inspection Records
(define-map inspections
  { inspection-id: uint }
  {
    equipment-id: uint,
    inspector-id: uint,
    inspection-date: uint,
    inspection-type: uint,
    passed: bool,
    findings: (string-ascii 500),
    photo-hash: (string-ascii 64),
    defects-found: uint
  }
)

;; Defect Records
(define-map defects
  { defect-id: uint }
  {
    equipment-id: uint,
    inspection-id: uint,
    severity: uint,
    description: (string-ascii 300),
    identified-date: uint,
    resolved: bool,
    resolution-date: uint,
    resolution-notes: (string-ascii 300)
  }
)

;; Equipment inspection history
(define-map equipment-inspection-history
  { equipment-id: uint, index: uint }
  { inspection-id: uint }
)

(define-map equipment-inspection-count
  { equipment-id: uint }
  { count: uint }
)

;; Public Functions

;; Register new fall protection equipment
(define-public (register-equipment
  (equipment-type (string-ascii 50))
  (manufacturer (string-ascii 100))
  (model (string-ascii 100))
  (serial-number (string-ascii 100))
  (installation-date uint)
  (max-load-capacity uint)
  (inspection-interval-days uint))
  (let
    (
      (new-equipment-id (+ (var-get equipment-id-nonce) u1))
      (next-due (+ installation-date (* inspection-interval-days u86400)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (map-set equipment
      { equipment-id: new-equipment-id }
      {
        equipment-type: equipment-type,
        manufacturer: manufacturer,
        model: model,
        serial-number: serial-number,
        installation-date: installation-date,
        max-load-capacity: max-load-capacity,
        status: status-active,
        last-inspection-date: u0,
        next-inspection-due: next-due,
        registered-by: tx-sender,
        registration-date: block-height
      }
    )
    (var-set equipment-id-nonce new-equipment-id)
    (ok new-equipment-id)
  )
)

;; Register certified inspector
(define-public (register-inspector
  (inspector-address principal)
  (name (string-ascii 100))
  (certification-number (string-ascii 50))
  (certification-expiry uint))
  (let
    (
      (new-inspector-id (+ (var-get inspector-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (asserts! (is-none (map-get? inspector-address-lookup { inspector-address: inspector-address })) err-already-exists)
    (map-set inspectors
      { inspector-id: new-inspector-id }
      {
        inspector-address: inspector-address,
        name: name,
        certification-number: certification-number,
        certification-expiry: certification-expiry,
        is-certified: true,
        inspections-completed: u0,
        registered-date: block-height
      }
    )
    (map-set inspector-address-lookup
      { inspector-address: inspector-address }
      { inspector-id: new-inspector-id }
    )
    (var-set inspector-id-nonce new-inspector-id)
    (ok new-inspector-id)
  )
)

;; Conduct equipment inspection
(define-public (conduct-inspection
  (equipment-id uint)
  (inspection-type uint)
  (passed bool)
  (findings (string-ascii 500))
  (photo-hash (string-ascii 64)))
  (let
    (
      (inspector-lookup (map-get? inspector-address-lookup { inspector-address: tx-sender }))
      (equipment-data (map-get? equipment { equipment-id: equipment-id }))
      (new-inspection-id (+ (var-get inspection-id-nonce) u1))
      (inspection-count-data (default-to { count: u0 } (map-get? equipment-inspection-count { equipment-id: equipment-id })))
    )
    (asserts! (is-some inspector-lookup) err-inspector-not-found)
    (asserts! (is-some equipment-data) err-equipment-not-found)
    
    (let
      (
        (inspector-id (get inspector-id (unwrap-panic inspector-lookup)))
        (inspector-data (unwrap-panic (map-get? inspectors { inspector-id: inspector-id })))
        (equip (unwrap-panic equipment-data))
      )
      (asserts! (get is-certified inspector-data) err-inspector-not-certified)
      (asserts! (not (is-eq (get status equip) status-retired)) err-invalid-status)
      
      ;; Create inspection record
      (map-set inspections
        { inspection-id: new-inspection-id }
        {
          equipment-id: equipment-id,
          inspector-id: inspector-id,
          inspection-date: block-height,
          inspection-type: inspection-type,
          passed: passed,
          findings: findings,
          photo-hash: photo-hash,
          defects-found: u0
        }
      )
      
      ;; Update equipment inspection history
      (map-set equipment-inspection-history
        { equipment-id: equipment-id, index: (get count inspection-count-data) }
        { inspection-id: new-inspection-id }
      )
      
      (map-set equipment-inspection-count
        { equipment-id: equipment-id }
        { count: (+ (get count inspection-count-data) u1) }
      )
      
      ;; Update equipment last inspection date
      (map-set equipment
        { equipment-id: equipment-id }
        (merge equip { last-inspection-date: block-height })
      )
      
      ;; Update inspector stats
      (map-set inspectors
        { inspector-id: inspector-id }
        (merge inspector-data { inspections-completed: (+ (get inspections-completed inspector-data) u1) })
      )
      
      (var-set inspection-id-nonce new-inspection-id)
      (ok new-inspection-id)
    )
  )
)

;; Document equipment defect
(define-public (document-defect
  (equipment-id uint)
  (inspection-id uint)
  (severity uint)
  (description (string-ascii 300)))
  (let
    (
      (inspector-lookup (map-get? inspector-address-lookup { inspector-address: tx-sender }))
      (inspection-data (map-get? inspections { inspection-id: inspection-id }))
      (equipment-data (map-get? equipment { equipment-id: equipment-id }))
      (new-defect-id (+ (var-get defect-id-nonce) u1))
    )
    (asserts! (is-some inspector-lookup) err-inspector-not-found)
    (asserts! (is-some inspection-data) err-inspection-not-found)
    (asserts! (is-some equipment-data) err-equipment-not-found)
    
    (let
      (
        (inspection (unwrap-panic inspection-data))
        (equip (unwrap-panic equipment-data))
      )
      (asserts! (is-eq (get equipment-id inspection) equipment-id) err-inspection-not-found)
      
      ;; Create defect record
      (map-set defects
        { defect-id: new-defect-id }
        {
          equipment-id: equipment-id,
          inspection-id: inspection-id,
          severity: severity,
          description: description,
          identified-date: block-height,
          resolved: false,
          resolution-date: u0,
          resolution-notes: ""
        }
      )
      
      ;; Update inspection defect count
      (map-set inspections
        { inspection-id: inspection-id }
        (merge inspection { defects-found: (+ (get defects-found inspection) u1) })
      )
      
      ;; If critical defect, quarantine equipment immediately
      (if (is-eq severity severity-critical)
        (map-set equipment
          { equipment-id: equipment-id }
          (merge equip { status: status-quarantined })
        )
        true
      )
      
      (var-set defect-id-nonce new-defect-id)
      (ok new-defect-id)
    )
  )
)

;; Resolve defect and restore equipment
(define-public (resolve-defect
  (defect-id uint)
  (resolution-notes (string-ascii 300)))
  (let
    (
      (defect-data (map-get? defects { defect-id: defect-id }))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (asserts! (is-some defect-data) err-defect-not-found)
    
    (let
      (
        (defect (unwrap-panic defect-data))
      )
      (asserts! (not (get resolved defect)) err-invalid-status)
      
      (map-set defects
        { defect-id: defect-id }
        (merge defect {
          resolved: true,
          resolution-date: block-height,
          resolution-notes: resolution-notes
        })
      )
      (ok true)
    )
  )
)

;; Update equipment status
(define-public (update-equipment-status
  (equipment-id uint)
  (new-status uint))
  (let
    (
      (equipment-data (map-get? equipment { equipment-id: equipment-id }))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (asserts! (is-some equipment-data) err-equipment-not-found)
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge (unwrap-panic equipment-data) { status: new-status })
    )
    (ok true)
  )
)

;; Revoke inspector certification
(define-public (revoke-inspector-certification (inspector-id uint))
  (let
    (
      (inspector-data (map-get? inspectors { inspector-id: inspector-id }))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (asserts! (is-some inspector-data) err-inspector-not-found)
    
    (map-set inspectors
      { inspector-id: inspector-id }
      (merge (unwrap-panic inspector-data) { is-certified: false })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get equipment details
(define-read-only (get-equipment (equipment-id uint))
  (ok (map-get? equipment { equipment-id: equipment-id }))
)

;; Get inspector details
(define-read-only (get-inspector (inspector-id uint))
  (ok (map-get? inspectors { inspector-id: inspector-id }))
)

;; Get inspector by address
(define-read-only (get-inspector-by-address (inspector-address principal))
  (match (map-get? inspector-address-lookup { inspector-address: inspector-address })
    lookup (ok (map-get? inspectors { inspector-id: (get inspector-id lookup) }))
    (ok none)
  )
)

;; Get inspection details
(define-read-only (get-inspection (inspection-id uint))
  (ok (map-get? inspections { inspection-id: inspection-id }))
)

;; Get defect details
(define-read-only (get-defect (defect-id uint))
  (ok (map-get? defects { defect-id: defect-id }))
)

;; Get equipment inspection count
(define-read-only (get-equipment-inspection-count (equipment-id uint))
  (ok (default-to { count: u0 } (map-get? equipment-inspection-count { equipment-id: equipment-id })))
)

;; Get specific inspection from equipment history
(define-read-only (get-equipment-inspection-at-index (equipment-id uint) (index uint))
  (ok (map-get? equipment-inspection-history { equipment-id: equipment-id, index: index }))
)

;; Check if equipment is due for inspection
(define-read-only (is-inspection-overdue (equipment-id uint))
  (match (map-get? equipment { equipment-id: equipment-id })
    equip (ok (> block-height (get next-inspection-due equip)))
    err-equipment-not-found
  )
)

;; Get current nonce values
(define-read-only (get-equipment-nonce)
  (ok (var-get equipment-id-nonce))
)

(define-read-only (get-inspector-nonce)
  (ok (var-get inspector-id-nonce))
)

(define-read-only (get-inspection-nonce)
  (ok (var-get inspection-id-nonce))
)

(define-read-only (get-defect-nonce)
  (ok (var-get defect-id-nonce))
)

