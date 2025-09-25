;; NetworkCore - Decentralized Professional Networking Smart Contract
;; A platform for building professional networks with merit-based reputation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-already-exists (err u104))

;; Data Variables
(define-data-var next-project-id uint u1)
(define-data-var network-fee uint u1000000) ;; 1 STX in microSTX

;; Data Maps
(define-map network-professionals 
  { professional-address: principal }
  {
    professional-handle: (string-ascii 50),
    professional-summary: (string-utf8 500),
    expertise-rating: uint,
    projects-count: uint,
    connections-count: uint,
    collaborating-count: uint,
    onboarded-at: uint,
    is-verified: bool
  }
)

(define-map professional-projects
  { project-id: uint }
  {
    project-lead: principal,
    project-description: (string-utf8 2000),
    endorsements-count: uint,
    collaborations-count: uint,
    launched-at: uint,
    funding-total: uint,
    is-featured: bool
  }
)

(define-map professional-connections
  { connector: principal, collaborator: principal }
  { connected-at: uint }
)

(define-map project-endorsements
  { project-id: uint, endorser: principal }
  { endorsed-at: uint }
)

(define-map project-funding
  { project-id: uint, funder: principal }
  { funding-amount: uint, funded-at: uint }
)

(define-map professional-metrics
  { professional-address: principal }
  {
    total-funding-received: uint,
    total-funding-provided: uint,
    stx-portfolio-value: uint,
    network-activity-duration: uint
  }
)

;; Helper Functions
(define-private (is-valid-professional-handle (professional-handle (string-ascii 50)))
  (and 
    (> (len professional-handle) u2)
    (< (len professional-handle) u51)
  )
)

(define-private (calculate-expertise-rating (professional principal))
  (let (
    (professional-data (unwrap! (map-get? network-professionals { professional-address: professional }) u0))
    (metrics (default-to 
      { total-funding-received: u0, total-funding-provided: u0, stx-portfolio-value: u0, network-activity-duration: u0 }
      (map-get? professional-metrics { professional-address: professional })
    ))
  )
  (+
    ;; Base rating from projects and professional activity
    (* (get projects-count professional-data) u10)
    (* (get connections-count professional-data) u5)
    ;; Funding received adds to expertise
    (/ (get total-funding-received metrics) u1000000)
    ;; STX portfolio contributes to expertise
    (/ (get stx-portfolio-value metrics) u10000000)
    ;; Network experience bonus
    (/ (get network-activity-duration metrics) u1000)
  ))
)

;; Public Functions

;; Join NetworkCore
(define-public (onboard-professional (professional-handle (string-ascii 50)) (professional-summary (string-utf8 500)))
  (let (
    (current-block burn-block-height)
  )
    (asserts! (is-valid-professional-handle professional-handle) err-invalid-input)
    (asserts! (is-none (map-get? network-professionals { professional-address: tx-sender })) err-already-exists)
    
    (map-set network-professionals 
      { professional-address: tx-sender }
      {
        professional-handle: professional-handle,
        professional-summary: professional-summary,
        expertise-rating: u0,
        projects-count: u0,
        connections-count: u0,
        collaborating-count: u0,
        onboarded-at: current-block,
        is-verified: false
      }
    )
    
    (map-set professional-metrics
      { professional-address: tx-sender }
      {
        total-funding-received: u0,
        total-funding-provided: u0,
        stx-portfolio-value: (stx-get-balance tx-sender),
        network-activity-duration: u0
      }
    )
    
    (ok true)
  )
)

;; Launch a new project
(define-public (launch-project (project-description (string-utf8 2000)))
  (let (
    (project-id (var-get next-project-id))
    (current-block burn-block-height)
    (professional-data (unwrap! (map-get? network-professionals { professional-address: tx-sender }) err-not-found))
  )
    (asserts! (> (len project-description) u0) err-invalid-input)
    (asserts! (<= (len project-description) u2000) err-invalid-input)
    
    ;; Create the project
    (map-set professional-projects
      { project-id: project-id }
      {
        project-lead: tx-sender,
        project-description: project-description,
        endorsements-count: u0,
        collaborations-count: u0,
        launched-at: current-block,
        funding-total: u0,
        is-featured: false
      }
    )
    
    ;; Update professional project count
    (map-set network-professionals
      { professional-address: tx-sender }
      (merge professional-data { projects-count: (+ (get projects-count professional-data) u1) })
    )
    
    ;; Increment project ID counter
    (var-set next-project-id (+ project-id u1))
    
    ;; Update expertise rating
    (try! (update-expertise-rating tx-sender))
    
    (ok project-id)
  )
)

;; Connect with another professional
(define-public (connect-professional (professional-to-connect principal))
  (let (
    (connector-data (unwrap! (map-get? network-professionals { professional-address: tx-sender }) err-not-found))
    (collaborator-data (unwrap! (map-get? network-professionals { professional-address: professional-to-connect }) err-not-found))
    (current-block burn-block-height)
  )
    (asserts! (not (is-eq tx-sender professional-to-connect)) err-invalid-input)
    (asserts! (is-none (map-get? professional-connections { connector: tx-sender, collaborator: professional-to-connect })) err-already-exists)
    
    ;; Create connection relationship
    (map-set professional-connections
      { connector: tx-sender, collaborator: professional-to-connect }
      { connected-at: current-block }
    )
    
    ;; Update connector's collaborating count
    (map-set network-professionals
      { professional-address: tx-sender }
      (merge connector-data { collaborating-count: (+ (get collaborating-count connector-data) u1) })
    )
    
    ;; Update collaborator's connections count
    (map-set network-professionals
      { professional-address: professional-to-connect }
      (merge collaborator-data { connections-count: (+ (get connections-count collaborator-data) u1) })
    )
    
    ;; Update expertise ratings
    (try! (update-expertise-rating tx-sender))
    (try! (update-expertise-rating professional-to-connect))
    
    (ok true)
  )
)

;; Endorse a project
(define-public (endorse-project (project-id uint))
  (let (
    (project-data (unwrap! (map-get? professional-projects { project-id: project-id }) err-not-found))
    (current-block burn-block-height)
  )
    (asserts! (is-some (map-get? network-professionals { professional-address: tx-sender })) err-unauthorized)
    (asserts! (is-none (map-get? project-endorsements { project-id: project-id, endorser: tx-sender })) err-already-exists)
    
    ;; Create endorsement record
    (map-set project-endorsements
      { project-id: project-id, endorser: tx-sender }
      { endorsed-at: current-block }
    )
    
    ;; Update project endorsement count
    (map-set professional-projects
      { project-id: project-id }
      (merge project-data { endorsements-count: (+ (get endorsements-count project-data) u1) })
    )
    
    ;; Update project lead's expertise
    (try! (update-expertise-rating (get project-lead project-data)))
    
    (ok true)
  )
)

;; Fund a project
(define-public (fund-project (project-id uint) (funding-amount uint))
  (let (
    (project-data (unwrap! (map-get? professional-projects { project-id: project-id }) err-not-found))
    (project-lead (get project-lead project-data))
    (current-block burn-block-height)
    (funder-metrics (default-to 
      { total-funding-received: u0, total-funding-provided: u0, stx-portfolio-value: u0, network-activity-duration: u0 }
      (map-get? professional-metrics { professional-address: tx-sender })
    ))
    (lead-metrics (default-to 
      { total-funding-received: u0, total-funding-provided: u0, stx-portfolio-value: u0, network-activity-duration: u0 }
      (map-get? professional-metrics { professional-address: project-lead })
    ))
  )
    (asserts! (> funding-amount u0) err-invalid-input)
    (asserts! (not (is-eq tx-sender project-lead)) err-invalid-input)
    
    ;; Transfer STX to project lead
    (try! (stx-transfer? funding-amount tx-sender project-lead))
    
    ;; Record the funding transfer
    (map-set project-funding
      { project-id: project-id, funder: tx-sender }
      { funding-amount: funding-amount, funded-at: current-block }
    )
    
    ;; Update project funding total
    (map-set professional-projects
      { project-id: project-id }
      (merge project-data { funding-total: (+ (get funding-total project-data) funding-amount) })
    )
    
    ;; Update funder metrics
    (map-set professional-metrics
      { professional-address: tx-sender }
      (merge funder-metrics { total-funding-provided: (+ (get total-funding-provided funder-metrics) funding-amount) })
    )
    
    ;; Update project lead metrics
    (map-set professional-metrics
      { professional-address: project-lead }
      (merge lead-metrics { total-funding-received: (+ (get total-funding-received lead-metrics) funding-amount) })
    )
    
    ;; Update expertise ratings
    (try! (update-expertise-rating tx-sender))
    (try! (update-expertise-rating project-lead))
    
    (ok true)
  )
)

;; Update professional expertise rating
(define-private (update-expertise-rating (professional principal))
  (let (
    (professional-data (unwrap! (map-get? network-professionals { professional-address: professional }) (err u0)))
    (new-rating (calculate-expertise-rating professional))
  )
    (map-set network-professionals
      { professional-address: professional }
      (merge professional-data { expertise-rating: new-rating })
    )
    (ok new-rating)
  )
)

;; Read-only functions

;; Get professional profile
(define-read-only (get-professional-profile (professional principal))
  (map-get? network-professionals { professional-address: professional })
)

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? professional-projects { project-id: project-id })
)

;; Check if professional is connected to another professional
(define-read-only (is-connected (connector principal) (collaborator principal))
  (is-some (map-get? professional-connections { connector: connector, collaborator: collaborator }))
)

;; Get professional metrics
(define-read-only (get-professional-metrics (professional principal))
  (map-get? professional-metrics { professional-address: professional })
)

;; Check if professional endorsed a project
(define-read-only (has-endorsed-project (project-id uint) (professional principal))
  (is-some (map-get? project-endorsements { project-id: project-id, endorser: professional }))
)

;; Get current project ID counter
(define-read-only (get-next-project-id)
  (var-get next-project-id))