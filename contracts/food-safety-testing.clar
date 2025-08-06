;; Food Safety Testing Contract
;; Tests food samples for contamination and foodborne pathogens

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-INPUT (err u201))
(define-constant ERR-TEST-NOT-FOUND (err u202))
(define-constant ERR-ESTABLISHMENT-NOT-FOUND (err u203))

;; Data Variables
(define-data-var next-test-id uint u1)
(define-data-var next-establishment-id uint u1)

;; Data Maps
(define-map authorized-inspectors principal bool)
(define-map food-establishments uint {
  name: (string-ascii 100),
  address: (string-ascii 200),
  license-number: (string-ascii 50),
  establishment-type: (string-ascii 50),
  owner: (string-ascii 100),
  registration-date: uint,
  current-rating: uint,
  last-inspection: uint,
  violations: uint,
  status: (string-ascii 20)
})

(define-map food-safety-tests uint {
  establishment-id: uint,
  sample-type: (string-ascii 100),
  collection-date: uint,
  test-date: uint,
  inspector: principal,
  pathogen-tests: (list 10 (string-ascii 50)),
  contamination-levels: (list 10 uint),
  results: (string-ascii 200),
  compliance-status: (string-ascii 20),
  corrective-actions: (string-ascii 500)
})

(define-map establishment-tests uint (list 50 uint))
(define-map pathogen-statistics (string-ascii 50) {
  total-detections: uint,
  establishments-affected: uint,
  last-detection: uint
})

;; Authorization Functions
(define-public (authorize-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-inspectors inspector true))
  )
)

;; Establishment Management
(define-public (register-establishment (name (string-ascii 100))
                                     (address (string-ascii 200))
                                     (license-number (string-ascii 50))
                                     (establishment-type (string-ascii 50))
                                     (owner (string-ascii 100)))
  (let ((establishment-id (var-get next-establishment-id))
        (current-time (unwrap-panic (get-block-info? time (- block-height u1)))))
    (begin
      (asserts! (default-to false (map-get? authorized-inspectors tx-sender)) ERR-NOT-AUTHORIZED)
      (asserts! (> (len name) u0) ERR-INVALID-INPUT)
      (asserts! (> (len license-number) u0) ERR-INVALID-INPUT)

      (map-set food-establishments establishment-id {
        name: name,
        address: address,
        license-number: license-number,
        establishment-type: establishment-type,
        owner: owner,
        registration-date: current-time,
        current-rating: u0,
        last-inspection: u0,
        violations: u0,
        status: "ACTIVE"
      })

      (var-set next-establishment-id (+ establishment-id u1))
      (ok establishment-id)
    )
  )
)

;; Food Safety Testing Functions
(define-public (submit-food-test (establishment-id uint)
                                (sample-type (string-ascii 100))
                                (collection-date uint)
                                (pathogen-tests (list 10 (string-ascii 50))))
  (let ((test-id (var-get next-test-id))
        (current-time (unwrap-panic (get-block-info? time (- block-height u1)))))
    (begin
      (asserts! (default-to false (map-get? authorized-inspectors tx-sender)) ERR-NOT-AUTHORIZED)
      (asserts! (is-some (map-get? food-establishments establishment-id)) ERR-ESTABLISHMENT-NOT-FOUND)
      (asserts! (> (len sample-type) u0) ERR-INVALID-INPUT)

      (map-set food-safety-tests test-id {
        establishment-id: establishment-id,
        sample-type: sample-type,
        collection-date: collection-date,
        test-date: current-time,
        inspector: tx-sender,
        pathogen-tests: pathogen-tests,
        contamination-levels: (list),
        results: "PENDING",
        compliance-status: "UNDER-REVIEW",
        corrective-actions: ""
      })

      (var-set next-test-id (+ test-id u1))
      (ok test-id)
    )
  )
)

(define-public (update-test-results (test-id uint)
                                   (contamination-levels (list 10 uint))
                                   (results (string-ascii 200))
                                   (compliance-status (string-ascii 20))
                                   (corrective-actions (string-ascii 500)))
  (let ((test-data (unwrap! (map-get? food-safety-tests test-id) ERR-TEST-NOT-FOUND)))
    (begin
      (asserts! (is-eq (get inspector test-data) tx-sender) ERR-NOT-AUTHORIZED)

      (map-set food-safety-tests test-id (merge test-data {
        contamination-levels: contamination-levels,
        results: results,
        compliance-status: compliance-status,
        corrective-actions: corrective-actions
      }))

      ;; Update establishment rating based on results
      (update-establishment-rating (get establishment-id test-data) compliance-status)

      (ok true)
    )
  )
)

;; Private function to update establishment rating
(define-private (update-establishment-rating (establishment-id uint) (compliance-status (string-ascii 20)))
  (let ((establishment-data (unwrap-panic (map-get? food-establishments establishment-id)))
        (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
        (new-rating (if (is-eq compliance-status "COMPLIANT") u5
                       (if (is-eq compliance-status "MINOR-VIOLATIONS") u3
                          (if (is-eq compliance-status "MAJOR-VIOLATIONS") u1 u0))))
        (new-violations (if (is-eq compliance-status "COMPLIANT")
                          (get violations establishment-data)
                          (+ (get violations establishment-data) u1))))
    (map-set food-establishments establishment-id (merge establishment-data {
      current-rating: new-rating,
      last-inspection: current-time,
      violations: new-violations
    }))
  )
)

;; Query Functions
(define-read-only (get-establishment (establishment-id uint))
  (map-get? food-establishments establishment-id)
)

(define-read-only (get-establishment-rating (establishment-id uint))
  (match (map-get? food-establishments establishment-id)
    establishment-data (some (get current-rating establishment-data))
    none
  )
)

(define-read-only (get-food-test (test-id uint))
  (map-get? food-safety-tests test-id)
)

(define-read-only (get-establishment-tests (establishment-id uint))
  (default-to (list) (map-get? establishment-tests establishment-id))
)

(define-read-only (get-pathogen-stats (pathogen (string-ascii 50)))
  (map-get? pathogen-statistics pathogen)
)

;; Public Health Functions
(define-public (issue-health-alert (establishment-id uint)
                                  (alert-type (string-ascii 50))
                                  (description (string-ascii 500)))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (default-to false (map-get? authorized-inspectors tx-sender))) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? food-establishments establishment-id)) ERR-ESTABLISHMENT-NOT-FOUND)

    ;; In a real implementation, this would trigger public notifications
    (ok true)
  )
)

(define-public (suspend-establishment (establishment-id uint) (reason (string-ascii 200)))
  (let ((establishment-data (unwrap! (map-get? food-establishments establishment-id) ERR-ESTABLISHMENT-NOT-FOUND)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

      (map-set food-establishments establishment-id (merge establishment-data {
        status: "SUSPENDED"
      }))

      (ok true)
    )
  )
)
