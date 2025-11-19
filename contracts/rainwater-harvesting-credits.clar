;; Rainwater Harvesting Credits System
;; A decentralized platform for incentivizing water conservation through tokenized credits

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-registered (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-invalid-quality (err u105))
(define-constant err-collection-not-found (err u106))
(define-constant err-invalid-recipient (err u107))
(define-constant err-community-not-found (err u108))
(define-constant err-supply-not-found (err u109))
(define-constant err-already-verified (err u110))
(define-constant err-invalid-parameters (err u111))
(define-constant err-low-reputation (err u112))

;; Data Variables
(define-data-var total-credits-minted uint u0)
(define-data-var total-water-harvested uint u0)
(define-data-var total-harvesters uint u0)
(define-data-var total-communities-served uint u0)
(define-data-var base-credit-rate uint u1000) ;; 1 credit per 1000 liters
(define-data-var quality-bonus-percentage uint u50) ;; up to 50% bonus
(define-data-var community-bonus-percentage uint u25) ;; 25% bonus
(define-data-var min-quality-score uint u60) ;; minimum quality threshold
(define-data-var collection-id-nonce uint u0)
(define-data-var supply-id-nonce uint u0)

;; Data Maps

;; Harvester profiles
(define-map harvesters
  principal
  {
    registered-at: uint,
    location: (string-ascii 100),
    capacity-liters: uint,
    total-collected: uint,
    total-supplied: uint,
    reputation-score: uint,
    active: bool,
    certification-level: uint
  }
)

;; Credit balances
(define-map credit-balances principal uint)

;; Collection events
(define-map collection-events
  uint
  {
    harvester: principal,
    volume-liters: uint,
    collection-date: uint,
    quality-score: uint,
    ph-level: uint,
    turbidity: uint,
    verified: bool,
    credits-minted: uint
  }
)

;; Community registrations
(define-map communities
  principal
  {
    name: (string-ascii 100),
    registered-at: uint,
    location: (string-ascii 100),
    population: uint,
    underserved: bool,
    total-water-received: uint
  }
)

;; Water supply records
(define-map supply-records
  uint
  {
    harvester: principal,
    community: principal,
    volume-supplied: uint,
    supply-date: uint,
    beneficiary-count: uint,
    verified: bool,
    quality-rating: uint
  }
)

;; Harvester stats by collection
(define-map harvester-collections principal (list 100 uint))

;; Community supply history
(define-map community-supplies principal (list 100 uint))

;; Quality reports
(define-map quality-reports
  { harvester: principal, report-id: uint }
  {
    report-date: uint,
    ph-level: uint,
    turbidity: uint,
    contaminants: uint,
    treatment-process: (string-ascii 50),
    verified-by: (optional principal)
  }
)

;; Transaction history
(define-map transactions
  uint
  {
    from: principal,
    to: principal,
    amount: uint,
    timestamp: uint,
    transaction-type: (string-ascii 20)
  }
)

(define-data-var transaction-nonce uint u0)
(define-data-var quality-report-nonce uint u0)

;; Private Functions

(define-private (calculate-credits (volume uint) (quality uint) (is-underserved bool))
  (let
    (
      (base-credits (/ volume (var-get base-credit-rate)))
      (quality-multiplier (if (>= quality u80)
        (+ u100 (var-get quality-bonus-percentage))
        (if (>= quality u70)
          (+ u100 u30)
          u100
        )
      ))
      (quality-adjusted (* base-credits quality-multiplier))
      (quality-credits (/ quality-adjusted u100))
      (community-multiplier (if is-underserved
        (+ u100 (var-get community-bonus-percentage))
        u100
      ))
      (final-credits (/ (* quality-credits community-multiplier) u100))
    )
    final-credits
  )
)

(define-private (update-reputation (harvester principal) (quality uint))
  (let
    (
      (harvester-data (unwrap-panic (map-get? harvesters harvester)))
      (current-reputation (get reputation-score harvester-data))
      (new-reputation (/ (+ current-reputation quality) u2))
    )
    (map-set harvesters harvester
      (merge harvester-data { reputation-score: new-reputation })
    )
    (ok new-reputation)
  )
)

;; Public Functions

;; Register as a harvester
(define-public (register-harvester (location (string-ascii 100)) (capacity uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? harvesters caller)) err-already-registered)
    (asserts! (> capacity u0) err-invalid-parameters)
    (map-set harvesters caller
      {
        registered-at: stacks-block-height,
        location: location,
        capacity-liters: capacity,
        total-collected: u0,
        total-supplied: u0,
        reputation-score: u50,
        active: true,
        certification-level: u1
      }
    )
    (var-set total-harvesters (+ (var-get total-harvesters) u1))
    (ok true)
  )
)

;; Update harvester profile
(define-public (update-harvester-capacity (new-capacity uint))
  (let
    (
      (caller tx-sender)
      (harvester-data (unwrap! (map-get? harvesters caller) err-not-registered))
    )
    (asserts! (> new-capacity u0) err-invalid-parameters)
    (map-set harvesters caller
      (merge harvester-data { capacity-liters: new-capacity })
    )
    (ok true)
  )
)

;; Record water collection
(define-public (record-collection (volume uint) (quality-score uint) (ph uint) (turbidity uint))
  (let
    (
      (caller tx-sender)
      (harvester-data (unwrap! (map-get? harvesters caller) err-not-registered))
      (collection-id (+ (var-get collection-id-nonce) u1))
    )
    (asserts! (> volume u0) err-invalid-amount)
    (asserts! (and (>= quality-score u0) (<= quality-score u100)) err-invalid-quality)
    (asserts! (>= quality-score (var-get min-quality-score)) err-invalid-quality)
    (asserts! (get active harvester-data) err-not-registered)
    
    (map-set collection-events collection-id
      {
        harvester: caller,
        volume-liters: volume,
        collection-date: stacks-block-height,
        quality-score: quality-score,
        ph-level: ph,
        turbidity: turbidity,
        verified: false,
        credits-minted: u0
      }
    )
    
    (var-set collection-id-nonce collection-id)
    (var-set total-water-harvested (+ (var-get total-water-harvested) volume))
    
    (map-set harvesters caller
      (merge harvester-data { total-collected: (+ (get total-collected harvester-data) volume) })
    )
    
    (ok collection-id)
  )
)

;; Mint credits for verified collection
(define-public (mint-credits-for-collection (collection-id uint) (is-underserved bool))
  (let
    (
      (caller tx-sender)
      (collection-data (unwrap! (map-get? collection-events collection-id) err-collection-not-found))
      (harvester (get harvester collection-data))
    )
    (asserts! (is-eq caller harvester) err-owner-only)
    (asserts! (not (get verified collection-data)) err-already-verified)
    
    (let
      (
        (volume (get volume-liters collection-data))
        (quality (get quality-score collection-data))
        (credits (calculate-credits volume quality is-underserved))
        (current-balance (default-to u0 (map-get? credit-balances harvester)))
      )
      (map-set credit-balances harvester (+ current-balance credits))
      (map-set collection-events collection-id
        (merge collection-data { verified: true, credits-minted: credits })
      )
      (var-set total-credits-minted (+ (var-get total-credits-minted) credits))
      (unwrap-panic (update-reputation harvester quality))
      (ok credits)
    )
  )
)

;; Register a community
(define-public (register-community (name (string-ascii 100)) (location (string-ascii 100)) (population uint) (underserved bool))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? communities caller)) err-already-registered)
    (asserts! (> population u0) err-invalid-parameters)
    
    (map-set communities caller
      {
        name: name,
        registered-at: stacks-block-height,
        location: location,
        population: population,
        underserved: underserved,
        total-water-received: u0
      }
    )
    (ok true)
  )
)

;; Record water supply to community
(define-public (supply-water-to-community (community principal) (volume uint) (beneficiary-count uint))
  (let
    (
      (caller tx-sender)
      (harvester-data (unwrap! (map-get? harvesters caller) err-not-registered))
      (community-data (unwrap! (map-get? communities community) err-community-not-found))
      (supply-id (+ (var-get supply-id-nonce) u1))
    )
    (asserts! (> volume u0) err-invalid-amount)
    (asserts! (> beneficiary-count u0) err-invalid-parameters)
    (asserts! (get active harvester-data) err-not-registered)
    
    (map-set supply-records supply-id
      {
        harvester: caller,
        community: community,
        volume-supplied: volume,
        supply-date: stacks-block-height,
        beneficiary-count: beneficiary-count,
        verified: false,
        quality-rating: u0
      }
    )
    
    (var-set supply-id-nonce supply-id)
    
    (map-set harvesters caller
      (merge harvester-data { total-supplied: (+ (get total-supplied harvester-data) volume) })
    )
    
    (map-set communities community
      (merge community-data { total-water-received: (+ (get total-water-received community-data) volume) })
    )
    
    (var-set total-communities-served (+ (var-get total-communities-served) u1))
    (ok supply-id)
  )
)

;; Verify water supply
(define-public (verify-supply (supply-id uint) (quality-rating uint))
  (let
    (
      (caller tx-sender)
      (supply-data (unwrap! (map-get? supply-records supply-id) err-supply-not-found))
      (community (get community supply-data))
    )
    (asserts! (is-eq caller community) err-invalid-recipient)
    (asserts! (not (get verified supply-data)) err-already-verified)
    (asserts! (and (>= quality-rating u0) (<= quality-rating u100)) err-invalid-quality)
    
    (map-set supply-records supply-id
      (merge supply-data { verified: true, quality-rating: quality-rating })
    )
    
    (let
      (
        (harvester (get harvester supply-data))
      )
      (unwrap-panic (update-reputation harvester quality-rating))
    )
    (ok true)
  )
)

;; Transfer credits
(define-public (transfer-credits (recipient principal) (amount uint))
  (let
    (
      (sender tx-sender)
      (sender-balance (default-to u0 (map-get? credit-balances sender)))
      (recipient-balance (default-to u0 (map-get? credit-balances recipient)))
      (tx-id (+ (var-get transaction-nonce) u1))
    )
    (asserts! (not (is-eq sender recipient)) err-invalid-recipient)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    
    (map-set credit-balances sender (- sender-balance amount))
    (map-set credit-balances recipient (+ recipient-balance amount))
    
    (map-set transactions tx-id
      {
        from: sender,
        to: recipient,
        amount: amount,
        timestamp: stacks-block-height,
        transaction-type: "transfer"
      }
    )
    
    (var-set transaction-nonce tx-id)
    (ok true)
  )
)

;; Submit quality report
(define-public (submit-quality-report (ph uint) (turbidity uint) (contaminants uint) (treatment (string-ascii 50)))
  (let
    (
      (caller tx-sender)
      (harvester-data (unwrap! (map-get? harvesters caller) err-not-registered))
      (report-id (+ (var-get quality-report-nonce) u1))
    )
    (asserts! (get active harvester-data) err-not-registered)
    
    (map-set quality-reports { harvester: caller, report-id: report-id }
      {
        report-date: stacks-block-height,
        ph-level: ph,
        turbidity: turbidity,
        contaminants: contaminants,
        treatment-process: treatment,
        verified-by: none
      }
    )
    
    (var-set quality-report-nonce report-id)
    (ok report-id)
  )
)

;; Deactivate harvester
(define-public (deactivate-harvester)
  (let
    (
      (caller tx-sender)
      (harvester-data (unwrap! (map-get? harvesters caller) err-not-registered))
    )
    (map-set harvesters caller
      (merge harvester-data { active: false })
    )
    (ok true)
  )
)

;; Reactivate harvester
(define-public (reactivate-harvester)
  (let
    (
      (caller tx-sender)
      (harvester-data (unwrap! (map-get? harvesters caller) err-not-registered))
    )
    (asserts! (>= (get reputation-score harvester-data) u40) err-low-reputation)
    (map-set harvesters caller
      (merge harvester-data { active: true })
    )
    (ok true)
  )
)

;; Admin: Update base credit rate
(define-public (set-base-credit-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-rate u0) err-invalid-parameters)
    (var-set base-credit-rate new-rate)
    (ok true)
  )
)

;; Admin: Update quality bonus
(define-public (set-quality-bonus (new-bonus uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-bonus u100) err-invalid-parameters)
    (var-set quality-bonus-percentage new-bonus)
    (ok true)
  )
)

;; Admin: Update minimum quality score
(define-public (set-min-quality-score (new-score uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= new-score u0) (<= new-score u100)) err-invalid-quality)
    (var-set min-quality-score new-score)
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-credit-balance (account principal))
  (ok (default-to u0 (map-get? credit-balances account)))
)

(define-read-only (get-harvester-info (harvester principal))
  (ok (map-get? harvesters harvester))
)

(define-read-only (get-collection-details (collection-id uint))
  (ok (map-get? collection-events collection-id))
)

(define-read-only (get-community-info (community principal))
  (ok (map-get? communities community))
)

(define-read-only (get-supply-record (supply-id uint))
  (ok (map-get? supply-records supply-id))
)

(define-read-only (get-total-credits-minted)
  (ok (var-get total-credits-minted))
)

(define-read-only (get-total-water-harvested)
  (ok (var-get total-water-harvested))
)

(define-read-only (get-total-harvesters)
  (ok (var-get total-harvesters))
)

(define-read-only (get-total-communities-served)
  (ok (var-get total-communities-served))
)

(define-read-only (get-base-credit-rate)
  (ok (var-get base-credit-rate))
)

(define-read-only (get-quality-bonus-percentage)
  (ok (var-get quality-bonus-percentage))
)

(define-read-only (get-community-bonus-percentage)
  (ok (var-get community-bonus-percentage))
)

(define-read-only (get-min-quality-score)
  (ok (var-get min-quality-score))
)

(define-read-only (get-transaction-details (tx-id uint))
  (ok (map-get? transactions tx-id))
)

(define-read-only (get-quality-report (harvester principal) (report-id uint))
  (ok (map-get? quality-reports { harvester: harvester, report-id: report-id }))
)

(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; title: rainwater-harvesting-credits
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

