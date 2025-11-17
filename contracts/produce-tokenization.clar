;; Agricultural Produce Tokenization Contract
;; Enables farmers to tokenize physical agricultural commodities for instant liquidity

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-price (err u106))
(define-constant err-order-not-found (err u107))
(define-constant err-invalid-quality (err u108))
(define-constant err-already-redeemed (err u109))
(define-constant err-not-auditor (err u110))
(define-constant err-calculation-error (err u111))

;; Data Variables
(define-data-var produce-nonce uint u0)
(define-data-var order-nonce uint u0)
(define-data-var platform-fee-rate uint u25) ;; 0.25% = 25 basis points
(define-data-var total-tokens-minted uint u0)
(define-data-var total-tokens-redeemed uint u0)

;; Data Maps
(define-map produce-registry
  { produce-id: uint }
  {
    owner: principal,
    crop-type: (string-ascii 50),
    quantity-kg: uint,
    quality-grade: (string-ascii 20),
    storage-location: (string-ascii 100),
    tokens-minted: uint,
    registration-block: uint,
    is-redeemed: bool,
    redemption-block: (optional uint)
  }
)

(define-map token-balances
  { holder: principal, produce-id: uint }
  { balance: uint }
)

(define-map market-orders
  { order-id: uint }
  {
    seller: principal,
    produce-id: uint,
    token-amount: uint,
    price-per-token: uint,
    is-active: bool,
    created-block: uint
  }
)

(define-map quality-certifications
  { produce-id: uint, auditor: principal }
  {
    certification-grade: (string-ascii 20),
    certification-block: uint,
    notes: (string-ascii 200)
  }
)

(define-map authorized-auditors
  { auditor: principal }
  { is-authorized: bool }
)

(define-map produce-transactions
  { tx-id: uint }
  {
    produce-id: uint,
    from: principal,
    to: principal,
    token-amount: uint,
    price-total: uint,
    transaction-block: uint
  }
)

(define-map user-produce-list
  { user: principal, index: uint }
  { produce-id: uint }
)

(define-map user-produce-count
  { user: principal }
  { count: uint }
)

(define-map produce-price-history
  { produce-id: uint, price-index: uint }
  {
    price: uint,
    quantity: uint,
    block-height: uint
  }
)

(define-map produce-price-count
  { produce-id: uint }
  { count: uint }
)

;; Private Functions
(define-private (get-balance-or-default (holder principal) (produce-id uint))
  (default-to
    { balance: u0 }
    (map-get? token-balances { holder: holder, produce-id: produce-id })
  )
)

(define-private (calculate-tokens-from-quantity (quantity-kg uint))
  ;; 1 kg = 1000 tokens (3 decimal places precision)
  (* quantity-kg u1000)
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u10000)
)

;; Read-Only Functions
(define-read-only (get-produce-details (produce-id uint))
  (map-get? produce-registry { produce-id: produce-id })
)

(define-read-only (get-token-balance (holder principal) (produce-id uint))
  (get balance (get-balance-or-default holder produce-id))
)

(define-read-only (get-market-order (order-id uint))
  (map-get? market-orders { order-id: order-id })
)

(define-read-only (get-quality-certification (produce-id uint) (auditor principal))
  (map-get? quality-certifications { produce-id: produce-id, auditor: auditor })
)

(define-read-only (is-authorized-auditor (auditor principal))
  (default-to
    false
    (get is-authorized (map-get? authorized-auditors { auditor: auditor }))
  )
)

(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-rate)
)

(define-read-only (get-total-tokens-minted)
  (var-get total-tokens-minted)
)

(define-read-only (get-total-tokens-redeemed)
  (var-get total-tokens-redeemed)
)

(define-read-only (get-produce-nonce)
  (var-get produce-nonce)
)

(define-read-only (get-order-nonce)
  (var-get order-nonce)
)

(define-read-only (get-user-produce-count (user principal))
  (default-to
    u0
    (get count (map-get? user-produce-count { user: user }))
  )
)

(define-read-only (get-user-produce-at-index (user principal) (index uint))
  (map-get? user-produce-list { user: user, index: index })
)

(define-read-only (get-produce-price-history (produce-id uint) (price-index uint))
  (map-get? produce-price-history { produce-id: produce-id, price-index: price-index })
)

(define-read-only (get-produce-price-count (produce-id uint))
  (default-to
    u0
    (get count (map-get? produce-price-count { produce-id: produce-id }))
  )
)

(define-read-only (get-latest-price (produce-id uint))
  (let
    (
      (price-count (get-produce-price-count produce-id))
    )
    (if (is-eq price-count u0)
      (ok u0)
      (match (get-produce-price-history produce-id (- price-count u1))
        price-record (ok (get price price-record))
        (ok u0)
      )
    )
  )
)

;; Public Functions
(define-public (register-produce (crop-type (string-ascii 50)) (quantity-kg uint) (quality-grade (string-ascii 20)) (storage-location (string-ascii 100)))
  (let
    (
      (produce-id (var-get produce-nonce))
      (tokens-to-mint (calculate-tokens-from-quantity quantity-kg))
      (user-count (get-user-produce-count tx-sender))
    )
    (asserts! (> quantity-kg u0) err-invalid-amount)
    (asserts! (> tokens-to-mint u0) err-calculation-error)
    
    (map-set produce-registry
      { produce-id: produce-id }
      {
        owner: tx-sender,
        crop-type: crop-type,
        quantity-kg: quantity-kg,
        quality-grade: quality-grade,
        storage-location: storage-location,
        tokens-minted: tokens-to-mint,
        registration-block: stacks-block-height,
        is-redeemed: false,
        redemption-block: none
      }
    )
    
    (map-set token-balances
      { holder: tx-sender, produce-id: produce-id }
      { balance: tokens-to-mint }
    )
    
    (map-set user-produce-list
      { user: tx-sender, index: user-count }
      { produce-id: produce-id }
    )
    
    (map-set user-produce-count
      { user: tx-sender }
      { count: (+ user-count u1) }
    )
    
    (var-set produce-nonce (+ produce-id u1))
    (var-set total-tokens-minted (+ (var-get total-tokens-minted) tokens-to-mint))
    
    (ok produce-id)
  )
)

(define-public (transfer-tokens (produce-id uint) (amount uint) (recipient principal))
  (let
    (
      (sender-balance (get-token-balance tx-sender produce-id))
      (recipient-balance (get-token-balance recipient produce-id))
      (produce-data (unwrap! (get-produce-details produce-id) err-not-found))
    )
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (is-eq (get is-redeemed produce-data) false) err-already-redeemed)
    
    (map-set token-balances
      { holder: tx-sender, produce-id: produce-id }
      { balance: (- sender-balance amount) }
    )
    
    (map-set token-balances
      { holder: recipient, produce-id: produce-id }
      { balance: (+ recipient-balance amount) }
    )
    
    (ok true)
  )
)

(define-public (create-sell-order (produce-id uint) (token-amount uint) (price-per-token uint))
  (let
    (
      (order-id (var-get order-nonce))
      (seller-balance (get-token-balance tx-sender produce-id))
      (produce-data (unwrap! (get-produce-details produce-id) err-not-found))
    )
    (asserts! (>= seller-balance token-amount) err-insufficient-balance)
    (asserts! (> token-amount u0) err-invalid-amount)
    (asserts! (> price-per-token u0) err-invalid-price)
    (asserts! (is-eq (get is-redeemed produce-data) false) err-already-redeemed)
    
    (map-set market-orders
      { order-id: order-id }
      {
        seller: tx-sender,
        produce-id: produce-id,
        token-amount: token-amount,
        price-per-token: price-per-token,
        is-active: true,
        created-block: stacks-block-height
      }
    )
    
    (var-set order-nonce (+ order-id u1))
    (ok order-id)
  )
)

(define-public (execute-buy-order (order-id uint) (token-amount uint))
  (let
    (
      (order (unwrap! (get-market-order order-id) err-order-not-found))
      (produce-id (get produce-id order))
      (seller (get seller order))
      (seller-balance (get-token-balance seller produce-id))
      (buyer-balance (get-token-balance tx-sender produce-id))
      (total-price (* token-amount (get price-per-token order)))
      (platform-fee (calculate-platform-fee total-price))
      (seller-amount (- total-price platform-fee))
      (price-count (get-produce-price-count produce-id))
    )
    (asserts! (get is-active order) err-order-not-found)
    (asserts! (<= token-amount (get token-amount order)) err-invalid-amount)
    (asserts! (> token-amount u0) err-invalid-amount)
    (asserts! (>= seller-balance token-amount) err-insufficient-balance)
    
    ;; Update seller balance
    (map-set token-balances
      { holder: seller, produce-id: produce-id }
      { balance: (- seller-balance token-amount) }
    )
    
    ;; Update buyer balance
    (map-set token-balances
      { holder: tx-sender, produce-id: produce-id }
      { balance: (+ buyer-balance token-amount) }
    )
    
    ;; Record price history
    (map-set produce-price-history
      { produce-id: produce-id, price-index: price-count }
      {
        price: (get price-per-token order),
        quantity: token-amount,
        block-height: stacks-block-height
      }
    )
    
    (map-set produce-price-count
      { produce-id: produce-id }
      { count: (+ price-count u1) }
    )
    
    ;; Update or close order
    (if (is-eq token-amount (get token-amount order))
      (map-set market-orders
        { order-id: order-id }
        (merge order { is-active: false })
      )
      (map-set market-orders
        { order-id: order-id }
        (merge order { token-amount: (- (get token-amount order) token-amount) })
      )
    )
    
    (ok { total-price: total-price, platform-fee: platform-fee, seller-amount: seller-amount })
  )
)

(define-public (cancel-sell-order (order-id uint))
  (let
    (
      (order (unwrap! (get-market-order order-id) err-order-not-found))
    )
    (asserts! (is-eq (get seller order) tx-sender) err-unauthorized)
    (asserts! (get is-active order) err-order-not-found)
    
    (map-set market-orders
      { order-id: order-id }
      (merge order { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (redeem-tokens (produce-id uint) (token-amount uint))
  (let
    (
      (produce-data (unwrap! (get-produce-details produce-id) err-not-found))
      (holder-balance (get-token-balance tx-sender produce-id))
      (total-tokens (get tokens-minted produce-data))
    )
    (asserts! (>= holder-balance token-amount) err-insufficient-balance)
    (asserts! (> token-amount u0) err-invalid-amount)
    (asserts! (is-eq (get is-redeemed produce-data) false) err-already-redeemed)
    
    ;; Burn tokens
    (map-set token-balances
      { holder: tx-sender, produce-id: produce-id }
      { balance: (- holder-balance token-amount) }
    )
    
    (var-set total-tokens-redeemed (+ (var-get total-tokens-redeemed) token-amount))
    
    ;; If all tokens redeemed, mark produce as redeemed
    (if (is-eq token-amount total-tokens)
      (map-set produce-registry
        { produce-id: produce-id }
        (merge produce-data { is-redeemed: true, redemption-block: (some stacks-block-height) })
      )
      true
    )
    
    (ok token-amount)
  )
)

(define-public (add-quality-certification (produce-id uint) (certification-grade (string-ascii 20)) (notes (string-ascii 200)))
  (let
    (
      (produce-data (unwrap! (get-produce-details produce-id) err-not-found))
    )
    (asserts! (is-authorized-auditor tx-sender) err-not-auditor)
    (asserts! (is-eq (get is-redeemed produce-data) false) err-already-redeemed)
    
    (map-set quality-certifications
      { produce-id: produce-id, auditor: tx-sender }
      {
        certification-grade: certification-grade,
        certification-block: stacks-block-height,
        notes: notes
      }
    )
    
    (ok true)
  )
)

;; Admin Functions
(define-public (authorize-auditor (auditor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-auditors
      { auditor: auditor }
      { is-authorized: true }
    )
    
    (ok true)
  )
)

(define-public (revoke-auditor (auditor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-auditors
      { auditor: auditor }
      { is-authorized: false }
    )
    
    (ok true)
  )
)

(define-public (update-platform-fee-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate u1000) err-invalid-amount) ;; Max 10%
    
    (var-set platform-fee-rate new-rate)
    (ok true)
  )
)

;; title: produce-tokenization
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

