;; JuryCoin - Jury Rewards Contract
;; Token distribution, reputation tracking, and participation incentives

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_NOT_FOUND (err u201))
(define-constant ERR_INVALID_AMOUNT (err u202))
(define-constant ERR_INSUFFICIENT_BALANCE (err u203))
(define-constant ERR_ALREADY_CLAIMED (err u204))
(define-constant ERR_NOT_VERIFIED (err u205))
(define-constant ERR_INVALID_REPUTATION (err u206))
(define-constant ERR_REDEMPTION_FAILED (err u207))
(define-constant ERR_INVALID_BENEFIT (err u208))
(define-constant ERR_STAKING_LOCKED (err u209))

;; Token Economics
(define-constant TOTAL_SUPPLY u100000000)        ;; 100M JRC tokens
(define-constant DECIMALS u6)                    ;; 6 decimal places
(define-constant MAX_REPUTATION u1000)           ;; Maximum reputation score
(define-constant MIN_STAKE_AMOUNT u1000)         ;; Minimum 1000 tokens for staking
(define-constant STAKE_LOCK_PERIOD u10080)       ;; 70 days lock period
(define-constant REPUTATION_DECAY_RATE u5)       ;; 5 points decay per month without activity

;; Bonus multipliers (in basis points)
(define-constant EXCELLENT_PERFORMANCE_BONUS u1500)  ;; 15% bonus
(define-constant GOOD_PERFORMANCE_BONUS u1000)       ;; 10% bonus
(define-constant RELIABILITY_BONUS u500)             ;; 5% bonus
(define-constant SENIORITY_BONUS u200)               ;; 2% per 10 cases

;; Data Variables
(define-data-var total-tokens-distributed uint u0)
(define-data-var total-reputation-updates uint u0)
(define-data-var contract-admin principal CONTRACT_OWNER)
(define-data-var treasury-balance uint u60000000) ;; 60M tokens for rewards
(define-data-var total-staked uint u0)

;; Data Maps
;; Citizen token balances
(define-map token-balances
    principal
    uint
)

;; Citizen reputation tracking
(define-map citizen-reputation
    principal
    {
        score: uint,                     ;; Current reputation (0-1000)
        total-cases: uint,               ;; Total cases participated
        completed-cases: uint,           ;; Successfully completed cases
        completion-rate: uint,           ;; Percentage completion rate
        average-performance: uint,       ;; Average performance score
        punctuality-score: uint,         ;; Punctuality rating
        reliability-score: uint,         ;; Reliability rating
        last-service: uint,              ;; Last service block height
        reputation-tier: (string-ascii 20), ;; Bronze, Silver, Gold, Platinum
        bonus-multiplier: uint           ;; Bonus multiplier based on reputation
    }
)

;; Token staking for reputation boost
(define-map token-stakes
    principal
    {
        staked-amount: uint,
        stake-start: uint,
        unlock-height: uint,
        reputation-boost: uint,
        rewards-earned: uint
    }
)

;; Reward claims tracking
(define-map reward-claims
    {citizen: principal, service-record-id: uint}
    {
        tokens-claimed: uint,
        claim-date: uint,
        bonus-applied: uint,
        reputation-at-claim: uint
    }
)

;; Benefit redemptions
(define-map benefit-redemptions
    principal
    {
        total-redeemed: uint,
        court-fees: uint,
        parking-vouchers: uint,
        dmv-passes: uint,
        tax-credits: uint,
        last-redemption: uint
    }
)

;; Available civic benefits
(define-map civic-benefits
    (string-ascii 30)
    {
        benefit-name: (string-ascii 30),
        token-cost: uint,
        available: bool,
        max-per-citizen: uint,
        description: (string-utf8 200)
    }
)

;; Participation incentives and bonuses
(define-map participation-bonuses
    principal
    {
        early-bird-bonuses: uint,
        perfect-attendance: uint,
        complex-case-bonuses: uint,
        consecutive-service: uint,
        peer-recognition: uint,
        total-bonuses-earned: uint
    }
)

;; Leaderboard tracking
(define-map reputation-leaderboard
    uint
    {
        rank: uint,
        citizen: principal,
        reputation-score: uint,
        total-service-days: uint,
        tokens-earned: uint
    }
)

;; Private Functions

;; Calculate reputation tier based on score
(define-private (get-reputation-tier (score uint))
    (if (<= score u250)
        "bronze"
        (if (<= score u500)
            "silver"
            (if (<= score u750)
                "gold"
                "platinum"
            )
        )
    )
)

;; Calculate bonus multiplier based on reputation
(define-private (get-bonus-multiplier (reputation-score uint) (completion-rate uint))
    (let 
        (
            (base-multiplier u10000) ;; 100% base (10000 basis points)
            (reputation-bonus (/ (* reputation-score u20) u100)) ;; Up to 200 basis points
            (reliability-bonus (if (>= completion-rate u95) RELIABILITY_BONUS u0))
        )
        (+ base-multiplier reputation-bonus reliability-bonus)
    )
)

;; Update reputation tier and multiplier
(define-private (update-reputation-tier (citizen principal) (new-score uint))
    (let 
        (
            (reputation-data (default-to 
                {score: u100, total-cases: u0, completed-cases: u0, completion-rate: u100, 
                 average-performance: u75, punctuality-score: u100, reliability-score: u100, 
                 last-service: u0, reputation-tier: "bronze", bonus-multiplier: u10000}
                (map-get? citizen-reputation citizen)
            ))
            (new-tier (get-reputation-tier new-score))
            (completion-rate (get completion-rate reputation-data))
            (new-multiplier (get-bonus-multiplier new-score completion-rate))
        )
        (map-set citizen-reputation citizen
            (merge reputation-data 
                {
                    score: new-score,
                    reputation-tier: new-tier,
                    bonus-multiplier: new-multiplier,
                    last-service: stacks-block-height
                }
            )
        )
    )
)

;; Calculate final token reward with bonuses
(define-private (calculate-final-reward (base-tokens uint) (reputation-score uint) (performance-score uint))
    (let 
        (
            (reputation-data (default-to 
                {score: u100, total-cases: u0, completed-cases: u0, completion-rate: u100, 
                 average-performance: u75, punctuality-score: u100, reliability-score: u100, 
                 last-service: u0, reputation-tier: "bronze", bonus-multiplier: u10000}
                (map-get? citizen-reputation tx-sender)
            ))
            (bonus-multiplier (get bonus-multiplier reputation-data))
            (performance-bonus (if (>= performance-score u90)
                EXCELLENT_PERFORMANCE_BONUS
                (if (>= performance-score u75)
                    GOOD_PERFORMANCE_BONUS
                    u0
                )
            ))
        )
        (/ (* base-tokens (+ bonus-multiplier performance-bonus)) u10000)
    )
)

;; Initialize civic benefits
(define-private (init-civic-benefits)
    (begin
        (map-set civic-benefits "court-fees" 
            {benefit-name: "court-fees", token-cost: u500, available: true, 
             max-per-citizen: u10, description: u"Waiver for court filing fees"})
        (map-set civic-benefits "parking-vouchers" 
            {benefit-name: "parking-vouchers", token-cost: u50, available: true, 
             max-per-citizen: u50, description: u"Free parking at government facilities"})
        (map-set civic-benefits "dmv-pass" 
            {benefit-name: "dmv-pass", token-cost: u200, available: true, 
             max-per-citizen: u12, description: u"Skip DMV lines with fast pass"})
        (map-set civic-benefits "tax-credits" 
            {benefit-name: "tax-credits", token-cost: u1000, available: true, 
             max-per-citizen: u5, description: u"Property tax credit vouchers"})
    )
)

;; Public Functions

;; Claim tokens for completed jury service
(define-public (claim-tokens (service-record-id uint) (base-tokens uint) (performance-score uint))
    (let 
        (
            (reputation-data (default-to 
                {score: u100, total-cases: u0, completed-cases: u0, completion-rate: u100, 
                 average-performance: u75, punctuality-score: u100, reliability-score: u100, 
                 last-service: u0, reputation-tier: "bronze", bonus-multiplier: u10000}
                (map-get? citizen-reputation tx-sender)
            ))
            (final-tokens (calculate-final-reward base-tokens (get score reputation-data) performance-score))
            (current-balance (default-to u0 (map-get? token-balances tx-sender)))
        )
        ;; Validation
        (asserts! (> final-tokens u0) ERR_INVALID_AMOUNT)
        (asserts! (<= final-tokens (var-get treasury-balance)) ERR_INSUFFICIENT_BALANCE)
        (asserts! (is-none (map-get? reward-claims {citizen: tx-sender, service-record-id: service-record-id})) ERR_ALREADY_CLAIMED)
        
        ;; Record claim
        (map-set reward-claims {citizen: tx-sender, service-record-id: service-record-id}
            {
                tokens-claimed: final-tokens,
                claim-date: stacks-block-height,
                bonus-applied: (- final-tokens base-tokens),
                reputation-at-claim: (get score reputation-data)
            }
        )
        
        ;; Update token balance
        (map-set token-balances tx-sender (+ current-balance final-tokens))
        
        ;; Update treasury and statistics
        (var-set treasury-balance (- (var-get treasury-balance) final-tokens))
        (var-set total-tokens-distributed (+ (var-get total-tokens-distributed) final-tokens))
        
        (ok final-tokens)
    )
)

;; Update citizen reputation based on service performance
(define-public (update-reputation 
    (citizen principal)
    (performance-score uint)
    (days-served uint)
    (case-completed bool)
)
    (let 
        (
            (reputation-data (default-to 
                {score: u100, total-cases: u0, completed-cases: u0, completion-rate: u100, 
                 average-performance: u75, punctuality-score: u100, reliability-score: u100, 
                 last-service: u0, reputation-tier: "bronze", bonus-multiplier: u10000}
                (map-get? citizen-reputation citizen)
            ))
            (new-total-cases (+ (get total-cases reputation-data) u1))
            (new-completed-cases (if case-completed 
                (+ (get completed-cases reputation-data) u1) 
                (get completed-cases reputation-data)
            ))
            (new-completion-rate (if (> new-total-cases u0)
                (/ (* new-completed-cases u100) new-total-cases)
                u100
            ))
            (new-avg-performance (/ (+ (* (get average-performance reputation-data) (get total-cases reputation-data)) performance-score) new-total-cases))
            (reputation-change (if case-completed
                (if (>= performance-score u90) u20
                    (if (>= performance-score u75) u10
                        (if (>= performance-score u60) u5 u0)
                    )
                )
                u0 ;; No penalty calculation (handled separately)
            ))
            (penalty (if case-completed u0 u15)) ;; Penalty for incomplete service
            (new-score-with-bonus (+ (get score reputation-data) reputation-change))
            (new-score-with-penalty (if (>= new-score-with-bonus penalty)
                (- new-score-with-bonus penalty)
                u0
            ))
            (new-score (if (> new-score-with-penalty MAX_REPUTATION)
                MAX_REPUTATION
                new-score-with-penalty
            ))
        )
        ;; Only admin or verified service records can update reputation
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
        
        ;; Update reputation data
        (map-set citizen-reputation citizen
            (merge reputation-data
                {
                    score: new-score,
                    total-cases: new-total-cases,
                    completed-cases: new-completed-cases,
                    completion-rate: new-completion-rate,
                    average-performance: new-avg-performance,
                    last-service: stacks-block-height
                }
            )
        )
        
        ;; Update tier and multiplier
        (update-reputation-tier citizen new-score)
        
        ;; Update statistics
        (var-set total-reputation-updates (+ (var-get total-reputation-updates) u1))
        
        (ok new-score)
    )
)

;; Redeem tokens for civic benefits
(define-public (redeem-tokens (benefit-type (string-ascii 30)) (quantity uint))
    (let 
        (
            (benefit-info (unwrap! (map-get? civic-benefits benefit-type) ERR_INVALID_BENEFIT))
            (token-cost (* (get token-cost benefit-info) quantity))
            (current-balance (default-to u0 (map-get? token-balances tx-sender)))
            (redemption-data (default-to 
                {total-redeemed: u0, court-fees: u0, parking-vouchers: u0, 
                 dmv-passes: u0, tax-credits: u0, last-redemption: u0}
                (map-get? benefit-redemptions tx-sender)
            ))
        )
        ;; Validation
        (asserts! (get available benefit-info) ERR_INVALID_BENEFIT)
        (asserts! (>= current-balance token-cost) ERR_INSUFFICIENT_BALANCE)
        (asserts! (> quantity u0) ERR_INVALID_AMOUNT)
        
        ;; Deduct tokens
        (map-set token-balances tx-sender (- current-balance token-cost))
        
        ;; Update redemption record
        (map-set benefit-redemptions tx-sender
            (merge redemption-data
                {
                    total-redeemed: (+ (get total-redeemed redemption-data) token-cost),
                    last-redemption: stacks-block-height
                }
            )
        )
        
        (ok token-cost)
    )
)

;; Stake tokens to boost reputation
(define-public (stake-tokens (amount uint))
    (let 
        (
            (current-balance (default-to u0 (map-get? token-balances tx-sender)))
            (unlock-height (+ stacks-block-height STAKE_LOCK_PERIOD))
            (reputation-boost (/ amount u100)) ;; 1 reputation point per 100 tokens staked
        )
        ;; Validation
        (asserts! (>= amount MIN_STAKE_AMOUNT) ERR_INVALID_AMOUNT)
        (asserts! (>= current-balance amount) ERR_INSUFFICIENT_BALANCE)
        (asserts! (is-none (map-get? token-stakes tx-sender)) ERR_STAKING_LOCKED)
        
        ;; Deduct tokens from balance
        (map-set token-balances tx-sender (- current-balance amount))
        
        ;; Create stake record
        (map-set token-stakes tx-sender
            {
                staked-amount: amount,
                stake-start: stacks-block-height,
                unlock-height: unlock-height,
                reputation-boost: reputation-boost,
                rewards-earned: u0
            }
        )
        
        ;; Update staking statistics
        (var-set total-staked (+ (var-get total-staked) amount))
        
        (ok amount)
    )
)

;; Unstake tokens after lock period
(define-public (unstake-tokens)
    (let 
        (
            (stake-data (unwrap! (map-get? token-stakes tx-sender) ERR_NOT_FOUND))
            (current-balance (default-to u0 (map-get? token-balances tx-sender)))
        )
        ;; Validation
        (asserts! (>= stacks-block-height (get unlock-height stake-data)) ERR_STAKING_LOCKED)
        
        ;; Return staked tokens
        (map-set token-balances tx-sender 
            (+ current-balance (get staked-amount stake-data))
        )
        
        ;; Update staking statistics
        (var-set total-staked (- (var-get total-staked) (get staked-amount stake-data)))
        
        ;; Remove stake record
        (map-delete token-stakes tx-sender)
        
        (ok (get staked-amount stake-data))
    )
)

;; Admin function to distribute bonus tokens
(define-public (distribute-bonus (citizen principal) (bonus-amount uint) (bonus-type (string-ascii 30)))
    (let 
        (
            (current-balance (default-to u0 (map-get? token-balances citizen)))
            (bonus-data (default-to 
                {early-bird-bonuses: u0, perfect-attendance: u0, complex-case-bonuses: u0, 
                 consecutive-service: u0, peer-recognition: u0, total-bonuses-earned: u0}
                (map-get? participation-bonuses citizen)
            ))
        )
        ;; Only admin can distribute bonuses
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
        (asserts! (> bonus-amount u0) ERR_INVALID_AMOUNT)
        
        ;; Add bonus to citizen balance
        (map-set token-balances citizen (+ current-balance bonus-amount))
        
        ;; Update bonus tracking
        (map-set participation-bonuses citizen
            (merge bonus-data
                {total-bonuses-earned: (+ (get total-bonuses-earned bonus-data) bonus-amount)}
            )
        )
        
        (ok bonus-amount)
    )
)

;; Read-only Functions

;; Get citizen token balance
(define-read-only (get-token-balance (citizen principal))
    (default-to u0 (map-get? token-balances citizen))
)

;; Get citizen reputation
(define-read-only (get-reputation (citizen principal))
    (default-to 
        {score: u100, total-cases: u0, completed-cases: u0, completion-rate: u100, 
         average-performance: u75, punctuality-score: u100, reliability-score: u100, 
         last-service: u0, reputation-tier: "bronze", bonus-multiplier: u10000}
        (map-get? citizen-reputation citizen)
    )
)

;; Calculate potential reward for service
(define-read-only (calculate-reward (base-tokens uint) (performance-score uint) (citizen principal))
    (let 
        (
            (reputation-data (get-reputation citizen))
            (bonus-multiplier (get bonus-multiplier reputation-data))
            (performance-bonus (if (>= performance-score u90)
                EXCELLENT_PERFORMANCE_BONUS
                (if (>= performance-score u75)
                    GOOD_PERFORMANCE_BONUS
                    u0
                )
            ))
        )
        (/ (* base-tokens (+ bonus-multiplier performance-bonus)) u10000)
    )
)

;; Get available civic benefits
(define-read-only (get-civic-benefit (benefit-type (string-ascii 30)))
    (map-get? civic-benefits benefit-type)
)

;; Get citizen staking information
(define-read-only (get-stake-info (citizen principal))
    (map-get? token-stakes citizen)
)

;; Get participation statistics
(define-read-only (get-participation-stats (citizen principal))
    (default-to 
        {early-bird-bonuses: u0, perfect-attendance: u0, complex-case-bonuses: u0, 
         consecutive-service: u0, peer-recognition: u0, total-bonuses-earned: u0}
        (map-get? participation-bonuses citizen)
    )
)

;; Get reward claim information
(define-read-only (get-reward-claim (citizen principal) (service-record-id uint))
    (map-get? reward-claims {citizen: citizen, service-record-id: service-record-id})
)

;; Get system token statistics
(define-read-only (get-token-stats)
    {
        total-supply: TOTAL_SUPPLY,
        total-distributed: (var-get total-tokens-distributed),
        treasury-balance: (var-get treasury-balance),
        total-staked: (var-get total-staked)
    }
)

;; Get leaderboard entry
(define-read-only (get-leaderboard-entry (rank uint))
    (map-get? reputation-leaderboard rank)
)

;; Initialize contract (call once)
(define-public (initialize-contract)
    (begin
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
        (init-civic-benefits)
        (ok true)
    )
)

;; title: jury-rewards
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

