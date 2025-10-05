;; Morning Routine Time Dilator Smart Contract
;; Fits 4-hour morning ritual into 20-minute window before work
;; Manages time compression algorithms and activity prioritization

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ACTIVITY-NOT-FOUND (err u101))
(define-constant ERR-ROUTINE-NOT-ACTIVE (err u102))
(define-constant ERR-INVALID-TIME-WINDOW (err u103))
(define-constant ERR-ACTIVITY-ALREADY-EXISTS (err u104))
(define-constant ERR-MAX-ACTIVITIES-REACHED (err u105))
(define-constant ERR-INSUFFICIENT-TIME (err u106))

;; Constants for system limits
(define-constant MAX-ACTIVITIES u50)
(define-constant MIN-TIME-WINDOW u5)
(define-constant MAX-TIME-WINDOW u240)
(define-constant BASE-EFFICIENCY u100)
(define-constant TIME-COMPRESSION-FACTOR u12)

;; Data structures
(define-map activities
  { activity-name: (string-ascii 50) }
  {
    ideal-duration: uint,
    minimum-duration: uint,
    priority-score: uint,
    streak-count: uint,
    last-completed: uint,
    creator: principal
  }
)

(define-map user-routines
  { user: principal }
  {
    total-activities: uint,
    available-window: uint,
    routine-active: bool,
    start-time: uint,
    completion-count: uint,
    efficiency-score: uint
  }
)

(define-map daily-schedule
  { user: principal, day: uint }
  {
    allocated-activities: (list 50 (string-ascii 50)),
    total-allocated-time: uint,
    compression-ratio: uint,
    schedule-optimized: bool
  }
)

;; Activity completion tracking
(define-map activity-completions
  { user: principal, activity: (string-ascii 50), day: uint }
  {
    completed: bool,
    actual-duration: uint,
    efficiency-rating: uint,
    completion-time: uint
  }
)

;; Public function: Register a new morning activity
(define-public (register-activity (activity-name (string-ascii 50)) (ideal-duration uint) (minimum-duration uint))
  (let (
    (activity-exists (is-some (map-get? activities { activity-name: activity-name })))
    (user-data (default-to 
      { total-activities: u0, available-window: u20, routine-active: false, start-time: u0, completion-count: u0, efficiency-score: u100 }
      (map-get? user-routines { user: tx-sender })
    ))
  )
    (asserts! (not activity-exists) ERR-ACTIVITY-ALREADY-EXISTS)
    (asserts! (< (get total-activities user-data) MAX-ACTIVITIES) ERR-MAX-ACTIVITIES-REACHED)
    (asserts! (>= ideal-duration minimum-duration) ERR-INVALID-TIME-WINDOW)
    (asserts! (<= minimum-duration u60) ERR-INVALID-TIME-WINDOW)
    
    (map-set activities
      { activity-name: activity-name }
      {
        ideal-duration: ideal-duration,
        minimum-duration: minimum-duration,
        priority-score: (+ ideal-duration (* minimum-duration u2)),
        streak-count: u0,
        last-completed: u0,
        creator: tx-sender
      }
    )
    
    (map-set user-routines
      { user: tx-sender }
      (merge user-data { total-activities: (+ (get total-activities user-data) u1) })
    )
    
    (ok true)
  )
)

;; Public function: Start morning routine with available time window
(define-public (start-routine (available-minutes uint))
  (let (
    (user-data (default-to 
      { total-activities: u0, available-window: u20, routine-active: false, start-time: u0, completion-count: u0, efficiency-score: u100 }
      (map-get? user-routines { user: tx-sender })
    ))
    (current-time stacks-block-height)
  )
    (asserts! (>= available-minutes MIN-TIME-WINDOW) ERR-INVALID-TIME-WINDOW)
    (asserts! (<= available-minutes MAX-TIME-WINDOW) ERR-INVALID-TIME-WINDOW)
    (asserts! (> (get total-activities user-data) u0) ERR-INSUFFICIENT-TIME)
    
    (map-set user-routines
      { user: tx-sender }
      (merge user-data {
        available-window: available-minutes,
        routine-active: true,
        start-time: current-time,
        completion-count: u0
      })
    )
    
    (unwrap! (optimize-schedule available-minutes) ERR-INVALID-TIME-WINDOW)
    (ok true)
  )
)

;; Public function: Complete an activity during routine
(define-public (complete-activity (activity-name (string-ascii 50)))
  (let (
    (activity-data (unwrap! (map-get? activities { activity-name: activity-name }) ERR-ACTIVITY-NOT-FOUND))
    (user-data (unwrap! (map-get? user-routines { user: tx-sender }) ERR-ROUTINE-NOT-ACTIVE))
    (current-time stacks-block-height)
    (current-day (/ current-time u144)) ;; Assuming ~144 blocks per day
  )
    (asserts! (get routine-active user-data) ERR-ROUTINE-NOT-ACTIVE)
    (asserts! (is-eq (get creator activity-data) tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Update activity completion
    (map-set activity-completions
      { user: tx-sender, activity: activity-name, day: current-day }
      {
        completed: true,
        actual-duration: (get minimum-duration activity-data),
        efficiency-rating: (calculate-efficiency-rating activity-name),
        completion-time: current-time
      }
    )
    
    ;; Update activity streak
    (map-set activities
      { activity-name: activity-name }
      (merge activity-data {
        streak-count: (+ (get streak-count activity-data) u1),
        last-completed: current-time
      })
    )
    
    ;; Update user routine progress
    (map-set user-routines
      { user: tx-sender }
      (merge user-data {
        completion-count: (+ (get completion-count user-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Public function: Get current routine status
(define-read-only (get-routine-status (user principal))
  (let (
    (user-data (map-get? user-routines { user: user }))
  )
    (match user-data
      routine-info (some {
        total-activities: (get total-activities routine-info),
        available-window: (get available-window routine-info),
        routine-active: (get routine-active routine-info),
        completion-count: (get completion-count routine-info),
        efficiency-score: (get efficiency-score routine-info)
      })
      none
    )
  )
)

;; Public function: Calculate routine efficiency score
(define-public (calculate-efficiency)
  (let (
    (user-data (unwrap! (map-get? user-routines { user: tx-sender }) ERR-ROUTINE-NOT-ACTIVE))
    (completion-rate (if (> (get total-activities user-data) u0)
      (/ (* (get completion-count user-data) u100) (get total-activities user-data))
      u0
    ))
    (time-efficiency (/ (* (get available-window user-data) u100) u240)) ;; Based on 4-hour ideal
    (combined-score (/ (+ completion-rate time-efficiency) u2))
  )
    (map-set user-routines
      { user: tx-sender }
      (merge user-data { efficiency-score: combined-score })
    )
    (ok combined-score)
  )
)

;; Private function: Optimize schedule based on available time
(define-private (optimize-schedule (available-time uint))
  (let (
    (current-day (/ stacks-block-height u144))
    (user-activities (get-user-activities tx-sender))
    (compressed-schedule (compress-activities user-activities available-time))
  )
    (map-set daily-schedule
      { user: tx-sender, day: current-day }
      {
        allocated-activities: compressed-schedule,
        total-allocated-time: available-time,
        compression-ratio: (/ (* u240 u100) available-time), ;; 240 min ideal / actual time
        schedule-optimized: true
      }
    )
    (ok true)
  )
)

;; Private function: Get user's registered activities
(define-private (get-user-activities (user principal))
  ;; Simplified - in full implementation would iterate through activities map
  (list "meditation" "exercise" "journaling" "breakfast" "planning")
)

;; Private function: Compress activities into available time window
(define-private (compress-activities (activity-list (list 50 (string-ascii 50))) (available-time uint))
  ;; Simplified compression algorithm - prioritize by importance and time efficiency
  activity-list ;; Return first N activities that fit in time window
)

;; Private function: Calculate efficiency rating for activity completion
(define-private (calculate-efficiency-rating (activity-name (string-ascii 50)))
  (let (
    (activity-data (unwrap-panic (map-get? activities { activity-name: activity-name })))
    (base-score BASE-EFFICIENCY)
    (streak-bonus (* (get streak-count activity-data) u5))
    (time-bonus (/ (get minimum-duration activity-data) u2))
  )
    (+ base-score streak-bonus time-bonus)
  )
)

;; Read-only function: Get activity details
(define-read-only (get-activity-details (activity-name (string-ascii 50)))
  (map-get? activities { activity-name: activity-name })
)

;; Read-only function: Get daily schedule
(define-read-only (get-daily-schedule (user principal) (day uint))
  (map-get? daily-schedule { user: user, day: day })
)

;; Read-only function: Check if activity completed today
(define-read-only (is-activity-completed-today (user principal) (activity-name (string-ascii 50)))
  (let (
    (current-day (/ stacks-block-height u144))
    (completion-data (map-get? activity-completions { user: user, activity: activity-name, day: current-day }))
  )
    (match completion-data
      completion-info (get completed completion-info)
      false
    )
  )
)

;; Public function: End routine and calculate final efficiency
(define-public (end-routine)
  (let (
    (user-data (unwrap! (map-get? user-routines { user: tx-sender }) ERR-ROUTINE-NOT-ACTIVE))
  )
    (asserts! (get routine-active user-data) ERR-ROUTINE-NOT-ACTIVE)
    
    (try! (calculate-efficiency))
    
    (map-set user-routines
      { user: tx-sender }
      (merge user-data { routine-active: false })
    )
    
    (ok (get efficiency-score user-data))
  )
)

;; Read-only function: Get user's activity streak
(define-read-only (get-activity-streak (activity-name (string-ascii 50)))
  (let (
    (activity-data (map-get? activities { activity-name: activity-name }))
  )
    (match activity-data
      activity-info (get streak-count activity-info)
      u0
    )
  )
)

;; title: morning-routine-time-dilator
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

