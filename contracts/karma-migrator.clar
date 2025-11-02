;; karma-migrator
;; Maps unresolved root causes to future product epics

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-BUG-NOT-FOUND (err u101))
(define-constant ERR-BUG-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-SEVERITY (err u103))
(define-constant ERR-EPIC-NOT-FOUND (err u104))
(define-constant ERR-LINK-ALREADY-EXISTS (err u105))
(define-constant ERR-INVALID-KARMA (err u106))

;; Data Variables
(define-data-var bug-counter uint u0)
(define-data-var epic-counter uint u0)
(define-data-var total-karma-points uint u0)

;; Data Maps

;; Bug registry - stores all bug information
(define-map bugs
  { bug-id: uint }
  {
    reporter: principal,
    root-cause: (string-ascii 500),
    severity: uint,
    closure-height: uint,
    karma-score: uint,
    is-active: bool,
    tags: (string-ascii 200)
  }
)

;; Epic registry - stores product epic information
(define-map epics
  { epic-id: uint }
  {
    creator: principal,
    title: (string-ascii 200),
    description: (string-ascii 500),
    creation-height: uint,
    linked-bug-count: uint,
    total-karma: uint
  }
)

;; Bug-Epic linkage - maps bugs to epics
(define-map bug-epic-links
  { bug-id: uint, epic-id: uint }
  {
    linked-by: principal,
    link-height: uint,
    impact-score: uint,
    notes: (string-ascii 300)
  }
)

;; User karma tracking
(define-map user-karma
  { user: principal }
  { total-karma: uint, bugs-reported: uint, epics-created: uint }
)

;; Bug status tracking
(define-map bug-status
  { bug-id: uint }
  { status: (string-ascii 50), last-updated: uint }
)

;; Read-only functions

(define-read-only (get-bug (bug-id uint))
  (ok (map-get? bugs { bug-id: bug-id }))
)

(define-read-only (get-epic (epic-id uint))
  (ok (map-get? epics { epic-id: epic-id }))
)

(define-read-only (get-bug-epic-link (bug-id uint) (epic-id uint))
  (ok (map-get? bug-epic-links { bug-id: bug-id, epic-id: epic-id }))
)

(define-read-only (get-user-karma (user principal))
  (default-to 
    { total-karma: u0, bugs-reported: u0, epics-created: u0 }
    (map-get? user-karma { user: user })
  )
)

(define-read-only (get-bug-status (bug-id uint))
  (ok (map-get? bug-status { bug-id: bug-id }))
)

(define-read-only (get-bug-counter)
  (ok (var-get bug-counter))
)

(define-read-only (get-epic-counter)
  (ok (var-get epic-counter))
)

(define-read-only (get-total-karma)
  (ok (var-get total-karma-points))
)

(define-read-only (calculate-karma-score (severity uint) (linked-epics uint))
  (ok (* severity (+ u1 linked-epics)))
)

;; Private functions

(define-private (update-user-karma (user principal) (karma-delta uint) (bug-delta uint) (epic-delta uint))
  (let
    (
      (current-karma (get-user-karma user))
    )
    (map-set user-karma
      { user: user }
      {
        total-karma: (+ (get total-karma current-karma) karma-delta),
        bugs-reported: (+ (get bugs-reported current-karma) bug-delta),
        epics-created: (+ (get epics-created current-karma) epic-delta)
      }
    )
  )
)

(define-private (validate-severity (severity uint))
  (and (>= severity u1) (<= severity u5))
)

;; Public functions

(define-public (register-bug-closure 
  (root-cause (string-ascii 500)) 
  (severity uint)
  (tags (string-ascii 200))
)
  (let
    (
      (new-bug-id (+ (var-get bug-counter) u1))
      (karma (if (validate-severity severity) severity u1))
    )
    (asserts! (validate-severity severity) ERR-INVALID-SEVERITY)
    
    (map-set bugs
      { bug-id: new-bug-id }
      {
        reporter: tx-sender,
        root-cause: root-cause,
        severity: severity,
        closure-height: stacks-block-height,
        karma-score: karma,
        is-active: true,
        tags: tags
      }
    )
    
    (map-set bug-status
      { bug-id: new-bug-id }
      { status: "closed", last-updated: stacks-block-height }
    )
    
    (var-set bug-counter new-bug-id)
    (var-set total-karma-points (+ (var-get total-karma-points) karma))
    (update-user-karma tx-sender karma u1 u0)
    
    (ok new-bug-id)
  )
)

(define-public (create-epic 
  (title (string-ascii 200))
  (description (string-ascii 500))
)
  (let
    (
      (new-epic-id (+ (var-get epic-counter) u1))
    )
    (map-set epics
      { epic-id: new-epic-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        creation-height: stacks-block-height,
        linked-bug-count: u0,
        total-karma: u0
      }
    )
    
    (var-set epic-counter new-epic-id)
    (update-user-karma tx-sender u0 u0 u1)
    
    (ok new-epic-id)
  )
)

(define-public (link-bug-to-epic 
  (bug-id uint) 
  (epic-id uint)
  (impact-score uint)
  (notes (string-ascii 300))
)
  (let
    (
      (bug-data (unwrap! (map-get? bugs { bug-id: bug-id }) ERR-BUG-NOT-FOUND))
      (epic-data (unwrap! (map-get? epics { epic-id: epic-id }) ERR-EPIC-NOT-FOUND))
      (existing-link (map-get? bug-epic-links { bug-id: bug-id, epic-id: epic-id }))
    )
    (asserts! (is-none existing-link) ERR-LINK-ALREADY-EXISTS)
    (asserts! (<= impact-score u100) ERR-INVALID-KARMA)
    
    (map-set bug-epic-links
      { bug-id: bug-id, epic-id: epic-id }
      {
        linked-by: tx-sender,
        link-height: stacks-block-height,
        impact-score: impact-score,
        notes: notes
      }
    )
    
    ;; Update epic with new link
    (map-set epics
      { epic-id: epic-id }
      (merge epic-data {
        linked-bug-count: (+ (get linked-bug-count epic-data) u1),
        total-karma: (+ (get total-karma epic-data) (get karma-score bug-data))
      })
    )
    
    (ok true)
  )
)

(define-public (update-bug-karma (bug-id uint) (new-karma uint))
  (let
    (
      (bug-data (unwrap! (map-get? bugs { bug-id: bug-id }) ERR-BUG-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get reporter bug-data)) (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-karma u1000) ERR-INVALID-KARMA)
    
    (map-set bugs
      { bug-id: bug-id }
      (merge bug-data { karma-score: new-karma })
    )
    
    (ok true)
  )
)

(define-public (deactivate-bug (bug-id uint))
  (let
    (
      (bug-data (unwrap! (map-get? bugs { bug-id: bug-id }) ERR-BUG-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get reporter bug-data)) (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
    
    (map-set bugs
      { bug-id: bug-id }
      (merge bug-data { is-active: false })
    )
    
    (map-set bug-status
      { bug-id: bug-id }
      { status: "archived", last-updated: stacks-block-height }
    )
    
    (ok true)
  )
)

;; title: karma-migrator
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

