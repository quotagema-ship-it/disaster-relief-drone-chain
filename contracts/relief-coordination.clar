;; Disaster Relief Drone Supply Chain Contract
;; Coordinates humanitarian aid delivery through verified drone routes

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-drone (err u102))
(define-constant err-invalid-supply (err u103))
(define-constant err-invalid-route (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-mission-not-found (err u106))
(define-constant err-mission-already-completed (err u107))
(define-constant err-drone-unavailable (err u108))
(define-constant err-route-not-approved (err u109))
(define-constant err-invalid-status (err u110))
(define-constant err-supply-depleted (err u111))
(define-constant err-already-exists (err u112))

;; Data Variables
(define-data-var total-drones uint u0)
(define-data-var total-supplies uint u0)
(define-data-var total-routes uint u0)
(define-data-var total-missions uint u0)
(define-data-var total-deliveries uint u0)
(define-data-var emergency-fund uint u0)
(define-data-var operational-costs uint u0)
(define-data-var contract-paused bool false)

;; Data Maps
(define-map coordinators principal bool)

(define-map drones
  { drone-id: uint }
  {
    operator: principal,
    model: (string-ascii 50),
    payload-capacity: uint,
    battery-level: uint,
    status: (string-ascii 20),
    latitude: int,
    longitude: int,
    total-missions: uint,
    last-maintenance: uint,
    is-active: bool
  }
)

(define-map supplies
  { supply-id: uint }
  {
    supply-type: (string-ascii 50),
    quantity: uint,
    unit-weight: uint,
    expiration-block: uint,
    origin: (string-ascii 100),
    is-verified: bool,
    reserved-quantity: uint,
    distributed-quantity: uint
  }
)

(define-map routes
  { route-id: uint }
  {
    start-lat: int,
    start-lon: int,
    end-lat: int,
    end-lon: int,
    distance-km: uint,
    max-altitude: uint,
    weather-status: (string-ascii 30),
    is-approved: bool,
    risk-level: uint,
    last-verified: uint
  }
)

(define-map missions
  { mission-id: uint }
  {
    drone-id: uint,
    supply-id: uint,
    route-id: uint,
    coordinator: principal,
    quantity: uint,
    status: (string-ascii 20),
    start-block: uint,
    end-block: uint,
    cost: uint,
    beneficiary-location: (string-ascii 100),
    confirmation-signature: (optional (string-ascii 64))
  }
)

(define-map donor-contributions
  { donor: principal }
  { total-donated: uint, missions-funded: uint }
)

(define-map mission-confirmations
  { mission-id: uint }
  { confirmed-by: principal, confirmation-block: uint, photo-hash: (string-ascii 64) }
)

;; Authorization Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-coordinator)
  (or (is-contract-owner) (default-to false (map-get? coordinators tx-sender)))
)

(define-public (add-coordinator (coordinator principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set coordinators coordinator true))
  )
)

(define-public (remove-coordinator (coordinator principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-delete coordinators coordinator))
  )
)

(define-public (toggle-pause)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (var-set contract-paused (not (var-get contract-paused))))
  )
)

;; Drone Management Functions
(define-public (register-drone (model (string-ascii 50)) (payload-capacity uint))
  (let
    (
      (drone-id (+ (var-get total-drones) u1))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (asserts! (not (var-get contract-paused)) err-invalid-status)
    (asserts! (> payload-capacity u0) err-invalid-drone)
    (map-set drones
      { drone-id: drone-id }
      {
        operator: tx-sender,
        model: model,
        payload-capacity: payload-capacity,
        battery-level: u100,
        status: "ready",
        latitude: 0,
        longitude: 0,
        total-missions: u0,
        last-maintenance: burn-block-height,
        is-active: true
      }
    )
    (var-set total-drones drone-id)
    (ok drone-id)
  )
)

(define-public (update-drone-status (drone-id uint) (new-status (string-ascii 20)) (battery uint) (lat int) (lon int))
  (let
    (
      (drone (unwrap! (map-get? drones { drone-id: drone-id }) err-invalid-drone))
    )
    (asserts! (or (is-coordinator) (is-eq tx-sender (get operator drone))) err-not-authorized)
    (asserts! (<= battery u100) err-invalid-status)
    (map-set drones
      { drone-id: drone-id }
      (merge drone {
        status: new-status,
        battery-level: battery,
        latitude: lat,
        longitude: lon
      })
    )
    (ok true)
  )
)

(define-public (deactivate-drone (drone-id uint))
  (let
    (
      (drone (unwrap! (map-get? drones { drone-id: drone-id }) err-invalid-drone))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (map-set drones
      { drone-id: drone-id }
      (merge drone { is-active: false, status: "inactive" })
    )
    (ok true)
  )
)

;; Supply Management Functions
(define-public (add-supply (supply-type (string-ascii 50)) (quantity uint) (unit-weight uint) (expiration-block uint) (origin (string-ascii 100)))
  (let
    (
      (supply-id (+ (var-get total-supplies) u1))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (asserts! (> quantity u0) err-invalid-supply)
    (asserts! (> expiration-block burn-block-height) err-invalid-supply)
    (map-set supplies
      { supply-id: supply-id }
      {
        supply-type: supply-type,
        quantity: quantity,
        unit-weight: unit-weight,
        expiration-block: expiration-block,
        origin: origin,
        is-verified: true,
        reserved-quantity: u0,
        distributed-quantity: u0
      }
    )
    (var-set total-supplies supply-id)
    (ok supply-id)
  )
)

(define-public (update-supply-quantity (supply-id uint) (new-quantity uint))
  (let
    (
      (supply (unwrap! (map-get? supplies { supply-id: supply-id }) err-invalid-supply))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (map-set supplies
      { supply-id: supply-id }
      (merge supply { quantity: new-quantity })
    )
    (ok true)
  )
)

;; Route Management Functions
(define-public (register-route (start-lat int) (start-lon int) (end-lat int) (end-lon int) (distance-km uint) (max-altitude uint) (weather (string-ascii 30)) (risk uint))
  (let
    (
      (route-id (+ (var-get total-routes) u1))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (asserts! (> distance-km u0) err-invalid-route)
    (asserts! (<= risk u10) err-invalid-route)
    (map-set routes
      { route-id: route-id }
      {
        start-lat: start-lat,
        start-lon: start-lon,
        end-lat: end-lat,
        end-lon: end-lon,
        distance-km: distance-km,
        max-altitude: max-altitude,
        weather-status: weather,
        is-approved: false,
        risk-level: risk,
        last-verified: burn-block-height
      }
    )
    (var-set total-routes route-id)
    (ok route-id)
  )
)

(define-public (approve-route (route-id uint))
  (let
    (
      (route (unwrap! (map-get? routes { route-id: route-id }) err-invalid-route))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (map-set routes
      { route-id: route-id }
      (merge route { is-approved: true, last-verified: burn-block-height })
    )
    (ok true)
  )
)

(define-public (update-route-weather (route-id uint) (weather (string-ascii 30)) (new-risk uint))
  (let
    (
      (route (unwrap! (map-get? routes { route-id: route-id }) err-invalid-route))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (asserts! (<= new-risk u10) err-invalid-route)
    (map-set routes
      { route-id: route-id }
      (merge route {
        weather-status: weather,
        risk-level: new-risk,
        last-verified: burn-block-height
      })
    )
    (ok true)
  )
)

;; Mission Coordination Functions
(define-public (create-mission (drone-id uint) (supply-id uint) (route-id uint) (quantity uint) (beneficiary-loc (string-ascii 100)))
  (let
    (
      (mission-id (+ (var-get total-missions) u1))
      (drone (unwrap! (map-get? drones { drone-id: drone-id }) err-invalid-drone))
      (supply (unwrap! (map-get? supplies { supply-id: supply-id }) err-invalid-supply))
      (route (unwrap! (map-get? routes { route-id: route-id }) err-invalid-route))
      (mission-cost (* (get distance-km route) u50))
      (available-supply (- (get quantity supply) (get reserved-quantity supply)))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (asserts! (not (var-get contract-paused)) err-invalid-status)
    (asserts! (get is-active drone) err-drone-unavailable)
    (asserts! (get is-approved route) err-route-not-approved)
    (asserts! (>= available-supply quantity) err-supply-depleted)
    (asserts! (>= (get battery-level drone) u30) err-drone-unavailable)
    (asserts! (>= (var-get emergency-fund) mission-cost) err-insufficient-funds)
    (asserts! (is-eq (get status drone) "ready") err-drone-unavailable)
    (map-set missions
      { mission-id: mission-id }
      {
        drone-id: drone-id,
        supply-id: supply-id,
        route-id: route-id,
        coordinator: tx-sender,
        quantity: quantity,
        status: "assigned",
        start-block: burn-block-height,
        end-block: u0,
        cost: mission-cost,
        beneficiary-location: beneficiary-loc,
        confirmation-signature: none
      }
    )
    (map-set supplies
      { supply-id: supply-id }
      (merge supply { reserved-quantity: (+ (get reserved-quantity supply) quantity) })
    )
    (map-set drones
      { drone-id: drone-id }
      (merge drone { status: "in-mission" })
    )
    (var-set total-missions mission-id)
    (var-set emergency-fund (- (var-get emergency-fund) mission-cost))
    (var-set operational-costs (+ (var-get operational-costs) mission-cost))
    (ok mission-id)
  )
)

(define-public (update-mission-status (mission-id uint) (new-status (string-ascii 20)))
  (let
    (
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
    )
    (asserts! (or (is-coordinator) (is-eq tx-sender (get coordinator mission))) err-not-authorized)
    (map-set missions
      { mission-id: mission-id }
      (merge mission { status: new-status })
    )
    (ok true)
  )
)

(define-public (complete-mission (mission-id uint) (confirmation-sig (string-ascii 64)) (photo-hash (string-ascii 64)))
  (let
    (
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
      (drone (unwrap! (map-get? drones { drone-id: (get drone-id mission) }) err-invalid-drone))
      (supply (unwrap! (map-get? supplies { supply-id: (get supply-id mission) }) err-invalid-supply))
    )
    (asserts! (is-coordinator) err-not-authorized)
    (asserts! (not (is-eq (get status mission) "completed")) err-mission-already-completed)
    (map-set missions
      { mission-id: mission-id }
      (merge mission {
        status: "completed",
        end-block: burn-block-height,
        confirmation-signature: (some confirmation-sig)
      })
    )
    (map-set mission-confirmations
      { mission-id: mission-id }
      {
        confirmed-by: tx-sender,
        confirmation-block: burn-block-height,
        photo-hash: photo-hash
      }
    )
    (map-set supplies
      { supply-id: (get supply-id mission) }
      (merge supply {
        reserved-quantity: (- (get reserved-quantity supply) (get quantity mission)),
        distributed-quantity: (+ (get distributed-quantity supply) (get quantity mission))
      })
    )
    (map-set drones
      { drone-id: (get drone-id mission) }
      (merge drone {
        status: "ready",
        total-missions: (+ (get total-missions drone) u1)
      })
    )
    (var-set total-deliveries (+ (var-get total-deliveries) u1))
    (ok true)
  )
)

;; Funding Functions
(define-public (deposit-funds (amount uint))
  (begin
    (asserts! (> amount u0) err-insufficient-funds)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set emergency-fund (+ (var-get emergency-fund) amount))
    (match (map-get? donor-contributions { donor: tx-sender })
      contribution (map-set donor-contributions
        { donor: tx-sender }
        {
          total-donated: (+ (get total-donated contribution) amount),
          missions-funded: (get missions-funded contribution)
        }
      )
      (map-set donor-contributions
        { donor: tx-sender }
        { total-donated: amount, missions-funded: u0 }
      )
    )
    (ok true)
  )
)

(define-public (withdraw-funds (amount uint) (recipient principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= amount (var-get emergency-fund)) err-insufficient-funds)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set emergency-fund (- (var-get emergency-fund) amount))
    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-drone-info (drone-id uint))
  (map-get? drones { drone-id: drone-id })
)

(define-read-only (get-supply-info (supply-id uint))
  (map-get? supplies { supply-id: supply-id })
)

(define-read-only (get-route-info (route-id uint))
  (map-get? routes { route-id: route-id })
)

(define-read-only (get-mission-info (mission-id uint))
  (map-get? missions { mission-id: mission-id })
)

(define-read-only (get-mission-confirmation (mission-id uint))
  (map-get? mission-confirmations { mission-id: mission-id })
)

(define-read-only (get-donor-info (donor principal))
  (map-get? donor-contributions { donor: donor })
)

(define-read-only (get-total-drones)
  (ok (var-get total-drones))
)

(define-read-only (get-total-supplies)
  (ok (var-get total-supplies))
)

(define-read-only (get-total-routes)
  (ok (var-get total-routes))
)

(define-read-only (get-total-missions)
  (ok (var-get total-missions))
)

(define-read-only (get-total-deliveries)
  (ok (var-get total-deliveries))
)

(define-read-only (get-emergency-fund-balance)
  (ok (var-get emergency-fund))
)

(define-read-only (get-operational-costs)
  (ok (var-get operational-costs))
)

(define-read-only (is-paused)
  (ok (var-get contract-paused))
)

(define-read-only (check-coordinator (address principal))
  (ok (or (is-eq address contract-owner) (default-to false (map-get? coordinators address))))
)

;; title: relief-coordination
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

