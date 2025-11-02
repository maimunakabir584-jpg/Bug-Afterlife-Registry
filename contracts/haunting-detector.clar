;; haunting-detector
;; Flags PRs likely to be possessed by past regressions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-PR-NOT-FOUND (err u201))
(define-constant ERR-PR-ALREADY-EXISTS (err u202))
(define-constant ERR-PATTERN-NOT-FOUND (err u203))
(define-constant ERR-INVALID-RISK-SCORE (err u204))
(define-constant ERR-ASSESSMENT-EXISTS (err u205))
(define-constant ERR-INVALID-CONFIDENCE (err u206))

;; Risk severity levels
(define-constant RISK-CRITICAL u90)
(define-constant RISK-HIGH u70)
(define-constant RISK-MEDIUM u50)
(define-constant RISK-LOW u30)
(define-constant RISK-MINIMAL u10)

;; Data Variables
(define-data-var pr-counter uint u0)
(define-data-var pattern-counter uint u0)
(define-data-var total-assessments uint u0)
(define-data-var haunted-pr-count uint u0)

;; Data Maps

;; Pull request registry
(define-map pull-requests
  { pr-id: uint }
  {
    submitter: principal,
    title: (string-ascii 200),
    description: (string-ascii 500),
    submission-height: uint,
    file-count: uint,
    line-changes: uint,
    is-merged: bool
  }
)

;; Regression patterns registry
(define-map regression-patterns
  { pattern-id: uint }
  {
    creator: principal,
    pattern-name: (string-ascii 100),
    description: (string-ascii 400),
    severity: uint,
    occurrence-count: uint,
    file-pattern: (string-ascii 200),
    is-active: bool
  }
)

;; PR risk assessments
(define-map pr-assessments
  { pr-id: uint }
  {
    assessor: principal,
    risk-score: uint,
    matched-patterns: uint,
    assessment-height: uint,
    confidence-level: uint,
    recommendation: (string-ascii 300),
    is-haunted: bool
  }
)

;; Pattern matches for PRs
(define-map pr-pattern-matches
  { pr-id: uint, pattern-id: uint }
  {
    match-score: uint,
    detected-by: principal,
    detection-height: uint,
    notes: (string-ascii 200)
  }
)

;; User statistics
(define-map user-stats
  { user: principal }
  {
    prs-submitted: uint,
    haunted-prs: uint,
    patterns-created: uint,
    assessments-made: uint
  }
)

;; File risk tracking
(define-map file-risk-scores
  { file-path: (string-ascii 200) }
  {
    total-hauntings: uint,
    last-haunted: uint,
    risk-level: uint
  }
)

;; Read-only functions

(define-read-only (get-pr (pr-id uint))
  (ok (map-get? pull-requests { pr-id: pr-id }))
)

(define-read-only (get-pattern (pattern-id uint))
  (ok (map-get? regression-patterns { pattern-id: pattern-id }))
)

(define-read-only (get-pr-assessment (pr-id uint))
  (ok (map-get? pr-assessments { pr-id: pr-id }))
)

(define-read-only (get-pr-pattern-match (pr-id uint) (pattern-id uint))
  (ok (map-get? pr-pattern-matches { pr-id: pr-id, pattern-id: pattern-id }))
)

(define-read-only (get-user-stats (user principal))
  (default-to
    { prs-submitted: u0, haunted-prs: u0, patterns-created: u0, assessments-made: u0 }
    (map-get? user-stats { user: user })
  )
)

(define-read-only (get-file-risk (file-path (string-ascii 200)))
  (ok (map-get? file-risk-scores { file-path: file-path }))
)

(define-read-only (get-pr-counter)
  (ok (var-get pr-counter))
)

(define-read-only (get-pattern-counter)
  (ok (var-get pattern-counter))
)

(define-read-only (get-haunted-count)
  (ok (var-get haunted-pr-count))
)

(define-read-only (calculate-risk-level (matched-patterns uint) (file-count uint))
  (let
    (
      (base-risk (* matched-patterns u15))
      (file-multiplier (if (> file-count u10) u2 u1))
    )
    (ok (min (* base-risk file-multiplier) u100))
  )
)

(define-read-only (is-high-risk (risk-score uint))
  (ok (>= risk-score RISK-HIGH))
)

;; Private functions

(define-private (update-user-stats (user principal) (pr-delta uint) (haunted-delta uint) (pattern-delta uint) (assessment-delta uint))
  (let
    (
      (current-stats (get-user-stats user))
    )
    (map-set user-stats
      { user: user }
      {
        prs-submitted: (+ (get prs-submitted current-stats) pr-delta),
        haunted-prs: (+ (get haunted-prs current-stats) haunted-delta),
        patterns-created: (+ (get patterns-created current-stats) pattern-delta),
        assessments-made: (+ (get assessments-made current-stats) assessment-delta)
      }
    )
  )
)

(define-private (validate-risk-score (score uint))
  (and (>= score u0) (<= score u100))
)

(define-private (validate-confidence (confidence uint))
  (and (>= confidence u0) (<= confidence u100))
)

(define-private (min (a uint) (b uint))
  (if (<= a b) a b)
)

;; Public functions

(define-public (submit-pr
  (title (string-ascii 200))
  (description (string-ascii 500))
  (file-count uint)
  (line-changes uint)
)
  (let
    (
      (new-pr-id (+ (var-get pr-counter) u1))
    )
    (map-set pull-requests
      { pr-id: new-pr-id }
      {
        submitter: tx-sender,
        title: title,
        description: description,
        submission-height: stacks-block-height,
        file-count: file-count,
        line-changes: line-changes,
        is-merged: false
      }
    )
    
    (var-set pr-counter new-pr-id)
    (update-user-stats tx-sender u1 u0 u0 u0)
    
    (ok new-pr-id)
  )
)

(define-public (register-pattern
  (pattern-name (string-ascii 100))
  (description (string-ascii 400))
  (severity uint)
  (file-pattern (string-ascii 200))
)
  (let
    (
      (new-pattern-id (+ (var-get pattern-counter) u1))
    )
    (asserts! (validate-risk-score severity) ERR-INVALID-RISK-SCORE)
    
    (map-set regression-patterns
      { pattern-id: new-pattern-id }
      {
        creator: tx-sender,
        pattern-name: pattern-name,
        description: description,
        severity: severity,
        occurrence-count: u0,
        file-pattern: file-pattern,
        is-active: true
      }
    )
    
    (var-set pattern-counter new-pattern-id)
    (update-user-stats tx-sender u0 u0 u1 u0)
    
    (ok new-pattern-id)
  )
)

(define-public (assess-pr-risk
  (pr-id uint)
  (risk-score uint)
  (matched-patterns uint)
  (confidence-level uint)
  (recommendation (string-ascii 300))
)
  (let
    (
      (pr-data (unwrap! (map-get? pull-requests { pr-id: pr-id }) ERR-PR-NOT-FOUND))
      (existing-assessment (map-get? pr-assessments { pr-id: pr-id }))
      (is-haunted (>= risk-score RISK-HIGH))
    )
    (asserts! (is-none existing-assessment) ERR-ASSESSMENT-EXISTS)
    (asserts! (validate-risk-score risk-score) ERR-INVALID-RISK-SCORE)
    (asserts! (validate-confidence confidence-level) ERR-INVALID-CONFIDENCE)
    
    (map-set pr-assessments
      { pr-id: pr-id }
      {
        assessor: tx-sender,
        risk-score: risk-score,
        matched-patterns: matched-patterns,
        assessment-height: stacks-block-height,
        confidence-level: confidence-level,
        recommendation: recommendation,
        is-haunted: is-haunted
      }
    )
    
    (var-set total-assessments (+ (var-get total-assessments) u1))
    
    (if is-haunted
      (begin
        (var-set haunted-pr-count (+ (var-get haunted-pr-count) u1))
        (update-user-stats (get submitter pr-data) u0 u1 u0 u0)
      )
      true
    )
    
    (update-user-stats tx-sender u0 u0 u0 u1)
    
    (ok is-haunted)
  )
)

(define-public (match-pattern-to-pr
  (pr-id uint)
  (pattern-id uint)
  (match-score uint)
  (notes (string-ascii 200))
)
  (let
    (
      (pr-data (unwrap! (map-get? pull-requests { pr-id: pr-id }) ERR-PR-NOT-FOUND))
      (pattern-data (unwrap! (map-get? regression-patterns { pattern-id: pattern-id }) ERR-PATTERN-NOT-FOUND))
    )
    (asserts! (validate-risk-score match-score) ERR-INVALID-RISK-SCORE)
    
    (map-set pr-pattern-matches
      { pr-id: pr-id, pattern-id: pattern-id }
      {
        match-score: match-score,
        detected-by: tx-sender,
        detection-height: stacks-block-height,
        notes: notes
      }
    )
    
    ;; Update pattern occurrence count
    (map-set regression-patterns
      { pattern-id: pattern-id }
      (merge pattern-data {
        occurrence-count: (+ (get occurrence-count pattern-data) u1)
      })
    )
    
    (ok true)
  )
)

(define-public (update-file-risk
  (file-path (string-ascii 200))
  (risk-level uint)
)
  (let
    (
      (current-risk (default-to
        { total-hauntings: u0, last-haunted: u0, risk-level: u0 }
        (map-get? file-risk-scores { file-path: file-path })
      ))
    )
    (asserts! (validate-risk-score risk-level) ERR-INVALID-RISK-SCORE)
    
    (map-set file-risk-scores
      { file-path: file-path }
      {
        total-hauntings: (+ (get total-hauntings current-risk) u1),
        last-haunted: stacks-block-height,
        risk-level: risk-level
      }
    )
    
    (ok true)
  )
)

(define-public (deactivate-pattern (pattern-id uint))
  (let
    (
      (pattern-data (unwrap! (map-get? regression-patterns { pattern-id: pattern-id }) ERR-PATTERN-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get creator pattern-data)) (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
    
    (map-set regression-patterns
      { pattern-id: pattern-id }
      (merge pattern-data { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (merge-pr (pr-id uint))
  (let
    (
      (pr-data (unwrap! (map-get? pull-requests { pr-id: pr-id }) ERR-PR-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get submitter pr-data)) ERR-NOT-AUTHORIZED)
    
    (map-set pull-requests
      { pr-id: pr-id }
      (merge pr-data { is-merged: true })
    )
    
    (ok true)
  )
)

;; title: haunting-detector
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

