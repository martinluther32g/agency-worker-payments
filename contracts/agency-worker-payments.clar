;; Agency-Worker Payments Smart Contract
;; Automates payment distribution between workers and agencies with commission handling

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-insufficient-funds (err u106))
(define-constant err-invalid-commission (err u107))
(define-constant err-dispute-window-closed (err u108))
(define-constant err-job-not-completed (err u109))
(define-constant err-already-assigned (err u110))
(define-constant err-worker-limit-reached (err u111))
(define-constant err-not-assigned (err u112))

;; Minimum job payment in micro-STX
(define-constant min-job-payment u100)

;; Commission rate boundaries (in basis points: 500 = 5%, 3000 = 30%)
(define-constant min-commission-rate u500)
(define-constant max-commission-rate u3000)

;; Dispute window in blocks (approximately 3 days)
(define-constant dispute-window-blocks u432)

;; Maximum concurrent jobs per worker
(define-constant max-worker-jobs u5)

;; Job status codes
(define-constant status-open u1)
(define-constant status-assigned u2)
(define-constant status-in-progress u3)
(define-constant status-completed u4)
(define-constant status-disputed u5)
(define-constant status-paid u6)
(define-constant status-cancelled u7)

;; Data Variables
(define-data-var job-counter uint u0)
(define-data-var total-jobs-created uint u0)
(define-data-var total-payments-processed uint u0)
(define-data-var total-volume-processed uint u0)

;; Data Maps

;; Agency registration and commission rates
(define-map agencies
  principal
  {
    commission-rate: uint,
    total-earnings: uint,
    active-jobs: uint,
    joined-at: uint,
    is-active: bool
  }
)

;; Worker registration and status
(define-map workers
  principal
  {
    agency: principal,
    total-earned: uint,
    jobs-completed: uint,
    active-jobs: uint,
    joined-at: uint,
    is-available: bool
  }
)

;; Job postings and details
(define-map jobs
  uint
  {
    client: principal,
    agency: principal,
    worker: principal,
    payment-amount: uint,
    commission-amount: uint,
    worker-payment: uint,
    status: uint,
    created-at: uint,
    assigned-at: uint,
    completed-at: uint,
    description: (string-ascii 256)
  }
)

;; Worker pending payments
(define-map worker-balances
  principal
  uint
)

;; Agency pending balances
(define-map agency-balances
  principal
  uint
)

;; Track worker active job count
(define-map worker-active-jobs
  principal
  uint
)

;; Read-only functions

(define-read-only (get-job (job-id uint))
  (map-get? jobs job-id)
)

(define-read-only (get-agency (agency principal))
  (map-get? agencies agency)
)

(define-read-only (get-worker (worker principal))
  (map-get? workers worker)
)

(define-read-only (get-worker-balance (worker principal))
  (default-to u0 (map-get? worker-balances worker))
)

(define-read-only (get-agency-balance (agency principal))
  (default-to u0 (map-get? agency-balances agency))
)

(define-read-only (get-job-counter)
  (var-get job-counter)
)

(define-read-only (get-total-jobs-created)
  (var-get total-jobs-created)
)

(define-read-only (get-total-payments-processed)
  (var-get total-payments-processed)
)

(define-read-only (get-total-volume)
  (var-get total-volume-processed)
)

(define-read-only (calculate-commission (amount uint) (rate uint))
  (/ (* amount rate) u10000)
)

(define-read-only (is-agency-registered (agency principal))
  (is-some (map-get? agencies agency))
)

(define-read-only (is-worker-registered (worker principal))
  (is-some (map-get? workers worker))
)

(define-read-only (can-dispute-job (job-id uint) (current-height uint))
  (match (map-get? jobs job-id)
    job-data
      (and
        (is-eq (get status job-data) status-completed)
        (< current-height (+ (get completed-at job-data) dispute-window-blocks))
      )
    false
  )
)

;; Public functions

;; Register as an agency with commission rate
(define-public (register-agency (commission-rate uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (>= commission-rate min-commission-rate) err-invalid-commission)
    (asserts! (<= commission-rate max-commission-rate) err-invalid-commission)
    (asserts! (is-none (map-get? agencies caller)) err-already-exists)
    
    (ok (map-set agencies caller {
      commission-rate: commission-rate,
      total-earnings: u0,
      active-jobs: u0,
      joined-at: stacks-block-height,
      is-active: true
    }))
  )
)

;; Register as a worker under an agency
(define-public (register-worker (agency principal))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-some (map-get? agencies agency)) err-not-found)
    (asserts! (is-none (map-get? workers caller)) err-already-exists)
    
    (ok (map-set workers caller {
      agency: agency,
      total-earned: u0,
      jobs-completed: u0,
      active-jobs: u0,
      joined-at: stacks-block-height,
      is-available: true
    }))
  )
)

;; Client creates a new job posting
(define-public (create-job (payment-amount uint) (description (string-ascii 256)))
  (let
    (
      (caller tx-sender)
      (job-id (+ (var-get job-counter) u1))
    )
    (asserts! (>= payment-amount min-job-payment) err-invalid-amount)
    
    ;; Transfer payment to contract escrow
    (try! (stx-transfer? payment-amount caller (as-contract tx-sender)))
    
    ;; Create job entry
    (map-set jobs job-id {
      client: caller,
      agency: contract-owner,
      worker: contract-owner,
      payment-amount: payment-amount,
      commission-amount: u0,
      worker-payment: u0,
      status: status-open,
      created-at: stacks-block-height,
      assigned-at: u0,
      completed-at: u0,
      description: description
    })
    
    ;; Update counters
    (var-set job-counter job-id)
    (var-set total-jobs-created (+ (var-get total-jobs-created) u1))
    
    (ok job-id)
  )
)

;; Agency assigns a worker to a job
(define-public (assign-worker (job-id uint) (worker principal))
  (let
    (
      (caller tx-sender)
      (job-data (unwrap! (map-get? jobs job-id) err-not-found))
      (agency-data (unwrap! (map-get? agencies caller) err-unauthorized))
      (worker-data (unwrap! (map-get? workers worker) err-not-found))
      (worker-jobs (default-to u0 (map-get? worker-active-jobs worker)))
      (commission (calculate-commission (get payment-amount job-data) (get commission-rate agency-data)))
      (worker-payment (- (get payment-amount job-data) commission))
    )
    (asserts! (is-eq (get status job-data) status-open) err-invalid-status)
    (asserts! (is-eq (get agency worker-data) caller) err-unauthorized)
    (asserts! (< worker-jobs max-worker-jobs) err-worker-limit-reached)
    (asserts! (get is-available worker-data) err-unauthorized)
    
    ;; Update job with assignment details
    (map-set jobs job-id (merge job-data {
      agency: caller,
      worker: worker,
      commission-amount: commission,
      worker-payment: worker-payment,
      status: status-assigned,
      assigned-at: stacks-block-height
    }))
    
    ;; Update agency active jobs
    (map-set agencies caller (merge agency-data {
      active-jobs: (+ (get active-jobs agency-data) u1)
    }))
    
    ;; Update worker active jobs count
    (map-set worker-active-jobs worker (+ worker-jobs u1))
    
    (ok true)
  )
)

;; Worker accepts job assignment and starts work
(define-public (accept-assignment (job-id uint))
  (let
    (
      (caller tx-sender)
      (job-data (unwrap! (map-get? jobs job-id) err-not-found))
    )
    (asserts! (is-eq (get worker job-data) caller) err-unauthorized)
    (asserts! (is-eq (get status job-data) status-assigned) err-invalid-status)
    
    (ok (map-set jobs job-id (merge job-data {
      status: status-in-progress
    })))
  )
)

;; Worker marks job as completed, triggering payment distribution
(define-public (mark-completed (job-id uint))
  (let
    (
      (caller tx-sender)
      (job-data (unwrap! (map-get? jobs job-id) err-not-found))
      (worker-data (unwrap! (map-get? workers caller) err-not-found))
      (agency-data (unwrap! (map-get? agencies (get agency job-data)) err-not-found))
      (current-worker-balance (default-to u0 (map-get? worker-balances caller)))
      (current-agency-balance (default-to u0 (map-get? agency-balances (get agency job-data))))
      (worker-jobs (default-to u0 (map-get? worker-active-jobs caller)))
    )
    (asserts! (is-eq (get worker job-data) caller) err-unauthorized)
    (asserts! (is-eq (get status job-data) status-in-progress) err-invalid-status)
    
    ;; Update job status
    (map-set jobs job-id (merge job-data {
      status: status-completed,
      completed-at: stacks-block-height
    }))
    
    ;; Add payments to pending balances
    (map-set worker-balances caller (+ current-worker-balance (get worker-payment job-data)))
    (map-set agency-balances (get agency job-data) (+ current-agency-balance (get commission-amount job-data)))
    
    ;; Update worker stats
    (map-set workers caller (merge worker-data {
      jobs-completed: (+ (get jobs-completed worker-data) u1),
      active-jobs: (- (get active-jobs worker-data) u1)
    }))
    
    ;; Update agency stats
    (map-set agencies (get agency job-data) (merge agency-data {
      active-jobs: (- (get active-jobs agency-data) u1)
    }))
    
    ;; Decrease worker active jobs count
    (map-set worker-active-jobs caller (if (> worker-jobs u0) (- worker-jobs u1) u0))
    
    (ok true)
  )
)

;; Client disputes a completed job
(define-public (dispute-job (job-id uint))
  (let
    (
      (caller tx-sender)
      (job-data (unwrap! (map-get? jobs job-id) err-not-found))
    )
    (asserts! (is-eq (get client job-data) caller) err-unauthorized)
    (asserts! (is-eq (get status job-data) status-completed) err-invalid-status)
    (asserts! (< stacks-block-height (+ (get completed-at job-data) dispute-window-blocks)) err-dispute-window-closed)
    
    ;; Mark job as disputed
    (ok (map-set jobs job-id (merge job-data {
      status: status-disputed
    })))
  )
)

;; Worker claims their accumulated payment
(define-public (claim-payment)
  (let
    (
      (caller tx-sender)
      (balance (default-to u0 (map-get? worker-balances caller)))
      (worker-data (unwrap! (map-get? workers caller) err-not-found))
    )
    (asserts! (> balance u0) err-insufficient-funds)
    
    ;; Transfer payment from contract to worker
    (try! (as-contract (stx-transfer? balance tx-sender caller)))
    
    ;; Update worker balance and total earned
    (map-set worker-balances caller u0)
    (map-set workers caller (merge worker-data {
      total-earned: (+ (get total-earned worker-data) balance)
    }))
    
    ;; Update global stats
    (var-set total-payments-processed (+ (var-get total-payments-processed) u1))
    (var-set total-volume-processed (+ (var-get total-volume-processed) balance))
    
    (ok balance)
  )
)

;; Agency claims their accumulated commission
(define-public (claim-commission)
  (let
    (
      (caller tx-sender)
      (balance (default-to u0 (map-get? agency-balances caller)))
      (agency-data (unwrap! (map-get? agencies caller) err-not-found))
    )
    (asserts! (> balance u0) err-insufficient-funds)
    
    ;; Transfer commission from contract to agency
    (try! (as-contract (stx-transfer? balance tx-sender caller)))
    
    ;; Update agency balance and total earnings
    (map-set agency-balances caller u0)
    (map-set agencies caller (merge agency-data {
      total-earnings: (+ (get total-earnings agency-data) balance)
    }))
    
    ;; Update global stats
    (var-set total-payments-processed (+ (var-get total-payments-processed) u1))
    (var-set total-volume-processed (+ (var-get total-volume-processed) balance))
    
    (ok balance)
  )
)

;; Client cancels an open job and recovers payment
(define-public (cancel-job (job-id uint))
  (let
    (
      (caller tx-sender)
      (job-data (unwrap! (map-get? jobs job-id) err-not-found))
    )
    (asserts! (is-eq (get client job-data) caller) err-unauthorized)
    (asserts! (is-eq (get status job-data) status-open) err-invalid-status)
    
    ;; Return payment to client
    (try! (as-contract (stx-transfer? (get payment-amount job-data) tx-sender caller)))
    
    ;; Update job status
    (ok (map-set jobs job-id (merge job-data {
      status: status-cancelled
    })))
  )
)

;; Agency updates worker availability status
(define-public (toggle-worker-availability)
  (let
    (
      (caller tx-sender)
      (worker-data (unwrap! (map-get? workers caller) err-not-found))
    )
    (ok (map-set workers caller (merge worker-data {
      is-available: (not (get is-available worker-data))
    })))
  )
)

;; Agency toggles active status
(define-public (toggle-agency-status)
  (let
    (
      (caller tx-sender)
      (agency-data (unwrap! (map-get? agencies caller) err-not-found))
    )
    (ok (map-set agencies caller (merge agency-data {
      is-active: (not (get is-active agency-data))
    })))
  )
)

;; title: agency-worker-payments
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

