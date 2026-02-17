;; title: EventChain
;; version: 1.0.0
;; summary: Event coordination protocol with participatory preference aggregation and pooled funding mechanics
;; description:
;;   EventChain enables decentralized event creation, participant preference voting,
;;   and pooled STX funding. Organizers create events with an entry fee, add preference
;;   categories (e.g. Venue, Time, Format), and participants register by paying the fee
;;   into a shared pool. Participants then submit their option choices per category.
;;   When the organizer finalizes the event, majority-vote winners are determined per
;;   category and the pooled funds are disbursed to the organizer. If cancelled,
;;   participants may each claim a full refund.

;; traits
;;

;; token definitions
;;

;; ===========================
;; CONSTANTS
;; ===========================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-EVENT-NOT-FOUND       (err u101))
(define-constant ERR-EVENT-ALREADY-EXISTS  (err u102))
(define-constant ERR-EVENT-NOT-OPEN        (err u103))
(define-constant ERR-EVENT-NOT-FINALIZED   (err u104))
(define-constant ERR-EVENT-CANCELLED       (err u105))
(define-constant ERR-ALREADY-REGISTERED    (err u106))
(define-constant ERR-NOT-REGISTERED        (err u107))
(define-constant ERR-INVALID-PREFERENCE    (err u108))
(define-constant ERR-ALREADY-VOTED         (err u109))
(define-constant ERR-INSUFFICIENT-FUNDS    (err u110))
(define-constant ERR-INVALID-AMOUNT        (err u111))
(define-constant ERR-TRANSFER-FAILED       (err u112))
(define-constant ERR-NO-REFUND-DUE         (err u113))
(define-constant ERR-PAYOUT-FAILED         (err u114))
(define-constant ERR-INVALID-OPTION-COUNT  (err u115))

;; Event states
(define-constant STATE-OPEN       u1)
(define-constant STATE-FINALIZED  u2)
(define-constant STATE-CANCELLED  u3)

;; Limits
(define-constant MAX-PREFERENCE-OPTIONS    u5)
(define-constant MAX-PREFERENCE-CATEGORIES u4)
(define-constant MIN-ENTRY-FEE             u1000) ;; micro-STX (0.001 STX)

;; ===========================
;; DATA VARS
;; ===========================

(define-data-var event-nonce uint u0)

;; ===========================
;; DATA MAPS
;; ===========================

;; Core event record
(define-map events
  { event-id: uint }
  {
    organizer:         principal,
    title:             (string-ascii 64),
    description:       (string-ascii 256),
    entry-fee:         uint,          ;; micro-STX required per participant
    total-pool:        uint,          ;; total micro-STX collected
    participant-count: uint,
    state:             uint,          ;; STATE-OPEN | STATE-FINALIZED | STATE-CANCELLED
    winning-options:   (list 4 uint), ;; majority-vote winner per category (populated at finalization)
    created-at:        uint           ;; block height at creation
  }
)

;; Number of preference categories registered for each event
(define-map event-category-count
  { event-id: uint }
  { count: uint }
)

;; Preference category metadata
(define-map preference-categories
  { event-id: uint, category-index: uint }
  {
    name:         (string-ascii 32),
    option-count: uint               ;; number of options in this category (2..MAX-PREFERENCE-OPTIONS)
  }
)

;; Vote tallies: votes accumulated per option within a category
(define-map preference-tallies
  { event-id: uint, category-index: uint, option-index: uint }
  { votes: uint }
)

;; Participant registration and contribution record
(define-map participants
  { event-id: uint, participant: principal }
  {
    amount-contributed: uint,
    has-voted:          bool,
    refund-claimed:     bool
  }
)

;; Individual participant vote choices (one per category)
(define-map participant-votes
  { event-id: uint, participant: principal, category-index: uint }
  { chosen-option: uint }
)

;; ===========================
;; PRIVATE HELPERS
;; ===========================

;; Retrieve an event or return an error
(define-private (get-event-or-err (event-id uint))
  (match (map-get? events { event-id: event-id })
    event (ok event)
    ERR-EVENT-NOT-FOUND
  )
)

;; Increment the vote tally for a given option in a category
(define-private (increment-tally (event-id uint) (cat-idx uint) (opt-idx uint))
  (let (
    (key     { event-id: event-id, category-index: cat-idx, option-index: opt-idx })
    (current (default-to { votes: u0 } (map-get? preference-tallies key)))
  )
    (map-set preference-tallies key { votes: (+ (get votes current) u1) })
  )
)

;; Determine the winning option index (most votes) for a category.
;; Supports up to MAX-PREFERENCE-OPTIONS (5) options; ties broken by lower index.
(define-private (winning-option (event-id uint) (cat-idx uint) (option-count uint))
  (let (
    (v0 (get votes (default-to { votes: u0 } (map-get? preference-tallies { event-id: event-id, category-index: cat-idx, option-index: u0 }))))
    (v1 (get votes (default-to { votes: u0 } (map-get? preference-tallies { event-id: event-id, category-index: cat-idx, option-index: u1 }))))
    (v2 (get votes (default-to { votes: u0 } (map-get? preference-tallies { event-id: event-id, category-index: cat-idx, option-index: u2 }))))
    (v3 (get votes (default-to { votes: u0 } (map-get? preference-tallies { event-id: event-id, category-index: cat-idx, option-index: u3 }))))
    (v4 (get votes (default-to { votes: u0 } (map-get? preference-tallies { event-id: event-id, category-index: cat-idx, option-index: u4 }))))
    (best1   (if (> v1 v0) u1 u0))
    (bestv1  (if (> v1 v0) v1 v0))
    (best2   (if (and (> option-count u2) (> v2 bestv1)) u2 best1))
    (bestv2  (if (and (> option-count u2) (> v2 bestv1)) v2 bestv1))
    (best3   (if (and (> option-count u3) (> v3 bestv2)) u3 best2))
    (bestv3  (if (and (> option-count u3) (> v3 bestv2)) v3 bestv2))
    (best4   (if (and (> option-count u4) (> v4 bestv3)) u4 best3))
  )
    best4
  )
)

;; ===========================
;; PUBLIC FUNCTIONS
;; ===========================

;; Create a new event.
;; @param title       - human-readable event name (max 64 chars)
;; @param description - event details (max 256 chars)
;; @param entry-fee   - micro-STX each participant must contribute (min 1000)
;; @returns           - (ok event-id) on success
(define-public (create-event
    (title       (string-ascii 64))
    (description (string-ascii 256))
    (entry-fee   uint))
  (let (
    (new-id (+ (var-get event-nonce) u1))
  )
    (asserts! (>= entry-fee MIN-ENTRY-FEE) ERR-INVALID-AMOUNT)
    (var-set event-nonce new-id)
    (map-set events { event-id: new-id }
      {
        organizer:         tx-sender,
        title:             title,
        description:       description,
        entry-fee:         entry-fee,
        total-pool:        u0,
        participant-count: u0,
        state:             STATE-OPEN,
        winning-options:   (list u0 u0 u0 u0),
        created-at:        stacks-block-height
      }
    )
    (map-set event-category-count { event-id: new-id } { count: u0 })
    (ok new-id)
  )
)

;; Add a preference category to an open event (organizer only).
;; @param event-id     - target event
;; @param name         - category label, e.g. "Venue" (max 32 chars)
;; @param option-count - number of options participants can choose from (2-5)
;; @returns            - (ok category-index) on success
(define-public (add-preference-category
    (event-id     uint)
    (name         (string-ascii 32))
    (option-count uint))
  (let (
    (event    (try! (get-event-or-err event-id)))
    (cat-data (default-to { count: u0 } (map-get? event-category-count { event-id: event-id })))
    (cat-idx  (get count cat-data))
  )
    (asserts! (is-eq (get organizer event) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state event) STATE-OPEN) ERR-EVENT-NOT-OPEN)
    (asserts! (< cat-idx MAX-PREFERENCE-CATEGORIES) ERR-INVALID-OPTION-COUNT)
    (asserts! (and (>= option-count u2) (<= option-count MAX-PREFERENCE-OPTIONS)) ERR-INVALID-OPTION-COUNT)
    (map-set preference-categories
      { event-id: event-id, category-index: cat-idx }
      { name: name, option-count: option-count }
    )
    (map-set event-category-count { event-id: event-id } { count: (+ cat-idx u1) })
    (ok cat-idx)
  )
)

;; Register for an event and contribute the entry fee to the shared pool.
;; The entry fee is transferred from the caller to the contract.
;; @param event-id - target event
;; @returns        - (ok true) on success
(define-public (register-and-fund (event-id uint))
  (let (
    (event (try! (get-event-or-err event-id)))
    (fee   (get entry-fee event))
  )
    (asserts! (is-eq (get state event) STATE-OPEN) ERR-EVENT-NOT-OPEN)
    (asserts!
      (is-none (map-get? participants { event-id: event-id, participant: tx-sender }))
      ERR-ALREADY-REGISTERED
    )
    ;; Transfer entry fee into contract custody
    (try! (stx-transfer? fee tx-sender (as-contract tx-sender)))
    ;; Record participant
    (map-set participants
      { event-id: event-id, participant: tx-sender }
      { amount-contributed: fee, has-voted: false, refund-claimed: false }
    )
    ;; Update event totals
    (map-set events { event-id: event-id }
      (merge event {
        total-pool:        (+ (get total-pool event) fee),
        participant-count: (+ (get participant-count event) u1)
      })
    )
    (ok true)
  )
)

;; Submit preference votes for all categories of an open event.
;; Caller must be registered and must not have voted already.
;; @param event-id - target event
;; @param votes    - list of chosen option indices, one per category in order (max 4 entries)
;; @returns        - (ok true) on success
(define-public (submit-preferences
    (event-id uint)
    (votes    (list 4 uint)))
  (let (
    (event    (try! (get-event-or-err event-id)))
    (p-record (unwrap! (map-get? participants { event-id: event-id, participant: tx-sender }) ERR-NOT-REGISTERED))
    (num-cats (get count (default-to { count: u0 } (map-get? event-category-count { event-id: event-id }))))
  )
    (asserts! (is-eq (get state event) STATE-OPEN) ERR-EVENT-NOT-OPEN)
    (asserts! (not (get has-voted p-record)) ERR-ALREADY-VOTED)
    (asserts! (is-eq (len votes) num-cats) ERR-INVALID-PREFERENCE)

    ;; Process category 0
    (if (> num-cats u0)
      (let (
        (opt0 (unwrap! (element-at? votes u0) ERR-INVALID-PREFERENCE))
        (cat0 (unwrap! (map-get? preference-categories { event-id: event-id, category-index: u0 }) ERR-INVALID-PREFERENCE))
      )
        (asserts! (< opt0 (get option-count cat0)) ERR-INVALID-PREFERENCE)
        (map-set participant-votes { event-id: event-id, participant: tx-sender, category-index: u0 } { chosen-option: opt0 })
        (increment-tally event-id u0 opt0)
      )
      true
    )

    ;; Process category 1
    (if (> num-cats u1)
      (let (
        (opt1 (unwrap! (element-at? votes u1) ERR-INVALID-PREFERENCE))
        (cat1 (unwrap! (map-get? preference-categories { event-id: event-id, category-index: u1 }) ERR-INVALID-PREFERENCE))
      )
        (asserts! (< opt1 (get option-count cat1)) ERR-INVALID-PREFERENCE)
        (map-set participant-votes { event-id: event-id, participant: tx-sender, category-index: u1 } { chosen-option: opt1 })
        (increment-tally event-id u1 opt1)
      )
      true
    )

    ;; Process category 2
    (if (> num-cats u2)
      (let (
        (opt2 (unwrap! (element-at? votes u2) ERR-INVALID-PREFERENCE))
        (cat2 (unwrap! (map-get? preference-categories { event-id: event-id, category-index: u2 }) ERR-INVALID-PREFERENCE))
      )
        (asserts! (< opt2 (get option-count cat2)) ERR-INVALID-PREFERENCE)
        (map-set participant-votes { event-id: event-id, participant: tx-sender, category-index: u2 } { chosen-option: opt2 })
        (increment-tally event-id u2 opt2)
      )
      true
    )

    ;; Process category 3
    (if (> num-cats u3)
      (let (
        (opt3 (unwrap! (element-at? votes u3) ERR-INVALID-PREFERENCE))
        (cat3 (unwrap! (map-get? preference-categories { event-id: event-id, category-index: u3 }) ERR-INVALID-PREFERENCE))
      )
        (asserts! (< opt3 (get option-count cat3)) ERR-INVALID-PREFERENCE)
        (map-set participant-votes { event-id: event-id, participant: tx-sender, category-index: u3 } { chosen-option: opt3 })
        (increment-tally event-id u3 opt3)
      )
      true
    )

    ;; Mark participant as having voted
    (map-set participants
      { event-id: event-id, participant: tx-sender }
      (merge p-record { has-voted: true })
    )
    (ok true)
  )
)

;; Finalize the event (organizer only).
;; Aggregates preference votes to determine winning options and disburses
;; the full pool to the organizer.
;; @param event-id - target event
;; @returns        - (ok { winning-options, pool-disbursed }) on success
(define-public (finalize-event (event-id uint))
  (let (
    (event     (try! (get-event-or-err event-id)))
    (num-cats  (get count (default-to { count: u0 } (map-get? event-category-count { event-id: event-id }))))
    (pool      (get total-pool event))
    (organizer (get organizer event))
  )
    (asserts! (is-eq organizer tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state event) STATE-OPEN) ERR-EVENT-NOT-OPEN)

    ;; Determine winning option per category
    (let (
      (w0 (if (> num-cats u0)
            (winning-option event-id u0
              (get option-count (default-to { name: "", option-count: u2 }
                (map-get? preference-categories { event-id: event-id, category-index: u0 }))))
            u0))
      (w1 (if (> num-cats u1)
            (winning-option event-id u1
              (get option-count (default-to { name: "", option-count: u2 }
                (map-get? preference-categories { event-id: event-id, category-index: u1 }))))
            u0))
      (w2 (if (> num-cats u2)
            (winning-option event-id u2
              (get option-count (default-to { name: "", option-count: u2 }
                (map-get? preference-categories { event-id: event-id, category-index: u2 }))))
            u0))
      (w3 (if (> num-cats u3)
            (winning-option event-id u3
              (get option-count (default-to { name: "", option-count: u2 }
                (map-get? preference-categories { event-id: event-id, category-index: u3 }))))
            u0))
    )
      ;; Mark event finalized with winning options
      (map-set events { event-id: event-id }
        (merge event {
          state:           STATE-FINALIZED,
          winning-options: (list w0 w1 w2 w3)
        })
      )
      ;; Disburse pool to organizer
      (if (> pool u0)
        (try! (as-contract (stx-transfer? pool tx-sender organizer)))
        true
      )
      (ok { winning-options: (list w0 w1 w2 w3), pool-disbursed: pool })
    )
  )
)

;; Cancel the event (organizer only).
;; Once cancelled, registered participants may claim individual refunds.
;; @param event-id - target event
;; @returns        - (ok true) on success
(define-public (cancel-event (event-id uint))
  (let (
    (event (try! (get-event-or-err event-id)))
  )
    (asserts! (is-eq (get organizer event) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state event) STATE-OPEN) ERR-EVENT-NOT-OPEN)
    (map-set events { event-id: event-id }
      (merge event { state: STATE-CANCELLED })
    )
    (ok true)
  )
)

;; Claim a refund after event cancellation.
;; Returns the caller's contribution from the pool.
;; @param event-id - target event
;; @returns        - (ok refund-amount) on success
(define-public (claim-refund (event-id uint))
  (let (
    (event    (try! (get-event-or-err event-id)))
    (p-record (unwrap! (map-get? participants { event-id: event-id, participant: tx-sender }) ERR-NOT-REGISTERED))
    (amount   (get amount-contributed p-record))
  )
    (asserts! (is-eq (get state event) STATE-CANCELLED) ERR-EVENT-CANCELLED)
    (asserts! (not (get refund-claimed p-record)) ERR-NO-REFUND-DUE)
    (asserts! (> amount u0) ERR-NO-REFUND-DUE)
    ;; Update record before transfer (checks-effects-interactions)
    (map-set participants
      { event-id: event-id, participant: tx-sender }
      (merge p-record { refund-claimed: true })
    )
    ;; Return funds to participant
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (ok amount)
  )
)

;; ===========================
;; READ-ONLY FUNCTIONS
;; ===========================

;; Get full event details by ID
(define-read-only (get-event (event-id uint))
  (map-get? events { event-id: event-id })
)

;; Get total number of events created
(define-read-only (get-event-count)
  (var-get event-nonce)
)

;; Get preference category metadata for an event
(define-read-only (get-preference-category (event-id uint) (category-index uint))
  (map-get? preference-categories { event-id: event-id, category-index: category-index })
)

;; Get the number of preference categories for an event
(define-read-only (get-category-count (event-id uint))
  (get count (default-to { count: u0 } (map-get? event-category-count { event-id: event-id })))
)

;; Get the vote tally for a specific option within a category
(define-read-only (get-option-tally (event-id uint) (category-index uint) (option-index uint))
  (default-to u0
    (get votes (map-get? preference-tallies
      { event-id: event-id, category-index: category-index, option-index: option-index }))
  )
)

;; Get a participant's registration record
(define-read-only (get-participant (event-id uint) (participant principal))
  (map-get? participants { event-id: event-id, participant: participant })
)

;; Get a participant's vote choice for a specific preference category
(define-read-only (get-participant-vote (event-id uint) (participant principal) (category-index uint))
  (map-get? participant-votes { event-id: event-id, participant: participant, category-index: category-index })
)

;; Check whether a principal is registered for an event
(define-read-only (is-registered (event-id uint) (participant principal))
  (is-some (map-get? participants { event-id: event-id, participant: participant }))
)
