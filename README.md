# EventChain

Event coordination protocol with participatory preference aggregation and pooled funding mechanics.

EventChain is a decentralized smart contract built on the Stacks blockchain that enables trustless event organization. Organizers create events with a configurable entry fee, define structured preference categories for participant input, and collect contributions into a shared on-chain pool. Participants register, fund the pool, and vote on their preferences per category. When the event concludes, the contract tallies votes to determine majority winners per category and disburses the entire pool to the organizer. If an event is cancelled before finalization, every participant may independently claim a full refund.

---

## Table of Contents

- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
  - [Public Functions](#public-functions)
  - [Read-Only Functions](#read-only-functions)
  - [Error Codes](#error-codes)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)

---

## Features

- **Decentralized Event Creation**: Any principal on the Stacks network can create an event by specifying a title, description, and minimum entry fee. Events receive an auto-incremented unique identifier.

- **Structured Preference Categories**: Organizers define up to four preference categories per event (e.g., Venue, Time, Format, Theme). Each category holds between two and five discrete options that participants vote on.

- **Pooled STX Funding**: Participants pay an entry fee in STX (minimum 0.001 STX) upon registration. All contributions are held in contract custody and accumulate into a shared pool visible on-chain.

- **Participatory Preference Voting**: Registered participants submit one vote per preference category in a single transaction. Votes are recorded individually and tallied in real time. Each participant may vote only once.

- **Majority-Vote Aggregation**: At finalization, the contract determines the winning option per category by comparing vote tallies. Ties are broken deterministically in favour of the lower option index.

- **Automated Pool Disbursement**: When the organizer finalizes the event, the full accumulated pool is transferred to the organizer's address in the same transaction. Winning options are recorded permanently on-chain.

- **Cancellation and Refund Mechanics**: The organizer may cancel an open event at any time before finalization. Cancelled events enable each registered participant to independently claim a full refund of their contributed entry fee.

- **Transparent On-Chain State**: All event data, participant records, preference tallies, and vote choices are stored in on-chain maps and queryable at any time via read-only functions.

---

## Technical Specifications

| Property              | Value                                  |
|-----------------------|----------------------------------------|
| Blockchain            | Stacks                                 |
| Smart Contract Language | Clarity 2                            |
| Contract Version      | 1.0.0                                  |
| STX Unit              | micro-STX (1 STX = 1,000,000 micro-STX)|
| Minimum Entry Fee     | 1,000 micro-STX (0.001 STX)            |
| Maximum Preference Categories | 4 per event                  |
| Maximum Options per Category  | 5                            |
| Minimum Options per Category  | 2                            |
| Event State Model     | OPEN (1) -> FINALIZED (2) or CANCELLED (3) |
| Tie-Breaking Rule     | Lower option index wins on equal votes |

### Data Structures

**Event Record** (`events` map, keyed by `event-id`):

| Field               | Type              | Description                                              |
|---------------------|-------------------|----------------------------------------------------------|
| `organizer`         | principal         | Address that created the event                           |
| `title`             | string-ascii (64) | Human-readable event name                                |
| `description`       | string-ascii (256)| Event details                                            |
| `entry-fee`         | uint              | micro-STX required per participant                       |
| `total-pool`        | uint              | Accumulated micro-STX held by the contract               |
| `participant-count` | uint              | Number of registered participants                        |
| `state`             | uint              | Current event state (1=OPEN, 2=FINALIZED, 3=CANCELLED)  |
| `winning-options`   | list of 4 uints   | Majority-vote winner index per category (set at finalize)|
| `created-at`        | uint              | Stacks block height at creation                          |

**Preference Category** (`preference-categories` map, keyed by `event-id` + `category-index`):

| Field          | Type              | Description                             |
|----------------|-------------------|-----------------------------------------|
| `name`         | string-ascii (32) | Category label (e.g., "Venue")          |
| `option-count` | uint              | Number of options available (2 to 5)    |

**Participant Record** (`participants` map, keyed by `event-id` + `participant`):

| Field                | Type      | Description                                  |
|----------------------|-----------|----------------------------------------------|
| `amount-contributed` | uint      | micro-STX paid on registration               |
| `has-voted`          | bool      | Whether the participant has submitted votes  |
| `refund-claimed`     | bool      | Whether a refund has been collected          |

---

## Installation

### Prerequisites

- [Node.js](https://nodejs.org/) v18 or later
- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- A Stacks wallet with STX for deployment (mainnet/testnet)

### Clone and Set Up

```bash
git clone <repository-url>
cd EventChain/EventChain_contract
npm install
```

### Verify Contract Syntax

```bash
clarinet check
```

### Run Tests

```bash
npm test
```

or

```bash
clarinet test
```

---

## Usage Examples

The examples below show interactions using the Stacks CLI or Clarinet console. All STX amounts are expressed in micro-STX.

### 1. Create an Event

The organizer creates an event with a 10 STX entry fee:

```clarity
(contract-call? .EventChain create-event
  "Blockchain Summit 2026"
  "Annual gathering of Stacks builders and ecosystem contributors."
  u10000000)
;; Returns: (ok u1)  -- event-id 1 created
```

### 2. Add Preference Categories

The organizer adds categories before participants register:

```clarity
;; Add a "Venue" category with 3 options (option 0, 1, 2)
(contract-call? .EventChain add-preference-category u1 "Venue" u3)
;; Returns: (ok u0)  -- category index 0

;; Add a "Day" category with 2 options
(contract-call? .EventChain add-preference-category u1 "Day" u2)
;; Returns: (ok u1)  -- category index 1

;; Add a "Format" category with 4 options
(contract-call? .EventChain add-preference-category u1 "Format" u4)
;; Returns: (ok u2)  -- category index 2
```

### 3. Register and Fund

A participant registers and pays the entry fee into the pool:

```clarity
(contract-call? .EventChain register-and-fund u1)
;; Returns: (ok true)
;; 10 STX is transferred from the caller to the contract
```

### 4. Submit Preferences

The registered participant votes on all three categories in a single call. The list must contain one entry per category, in order:

```clarity
;; Vote: Venue=option 2, Day=option 0, Format=option 1
(contract-call? .EventChain submit-preferences u1 (list u2 u0 u1))
;; Returns: (ok true)
```

### 5. Query Event State

```clarity
;; Get full event details
(contract-call? .EventChain get-event u1)

;; Get vote tally for Venue category, option 2
(contract-call? .EventChain get-option-tally u1 u0 u2)

;; Check if an address is registered
(contract-call? .EventChain is-registered u1 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)

;; Get a participant's vote for the Venue category
(contract-call? .EventChain get-participant-vote u1 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 u0)
```

### 6. Finalize the Event

The organizer finalizes the event, triggering vote aggregation and pool disbursement:

```clarity
(contract-call? .EventChain finalize-event u1)
;; Returns: (ok { winning-options: (list u2 u0 u1 u0), pool-disbursed: u50000000 })
;; The full 50 STX pool is sent to the organizer's address
```

### 7. Cancel and Claim Refund

If the organizer cancels:

```clarity
;; Organizer cancels the event
(contract-call? .EventChain cancel-event u1)
;; Returns: (ok true)

;; Each participant individually claims their refund
(contract-call? .EventChain claim-refund u1)
;; Returns: (ok u10000000)  -- 10 STX returned to caller
```

---

## Contract Functions

### Public Functions

#### `create-event`

Creates a new event and assigns it a unique sequential ID.

```
(create-event (title (string-ascii 64)) (description (string-ascii 256)) (entry-fee uint))
=> (response uint uint)
```

| Parameter     | Type              | Constraint                    | Description                          |
|---------------|-------------------|-------------------------------|--------------------------------------|
| `title`       | string-ascii (64) | Non-empty                     | Human-readable event name            |
| `description` | string-ascii (256)| Non-empty                     | Event details                        |
| `entry-fee`   | uint              | >= 1000 micro-STX             | Fee each participant must pay        |

Returns `(ok event-id)` on success. Fails with `ERR-INVALID-AMOUNT` if the fee is below the minimum.

---

#### `add-preference-category`

Adds a preference category to an open event. Only the event organizer may call this function. Up to four categories can be added.

```
(add-preference-category (event-id uint) (name (string-ascii 32)) (option-count uint))
=> (response uint uint)
```

| Parameter      | Type              | Constraint      | Description                              |
|----------------|-------------------|-----------------|------------------------------------------|
| `event-id`     | uint              | Must exist      | Target event identifier                  |
| `name`         | string-ascii (32) | Non-empty       | Label for this category                  |
| `option-count` | uint              | 2 to 5 inclusive| Number of options participants choose from|

Returns `(ok category-index)` on success. Fails if the caller is not the organizer, the event is not open, the category limit (4) is already reached, or `option-count` is out of range.

---

#### `register-and-fund`

Registers the caller as a participant and transfers the event's entry fee from the caller to the contract. Each address may register only once per event.

```
(register-and-fund (event-id uint))
=> (response bool uint)
```

| Parameter  | Type | Constraint          | Description             |
|------------|------|---------------------|-------------------------|
| `event-id` | uint | Must be open        | Target event identifier |

Returns `(ok true)` on success. The caller's STX balance must be sufficient to cover the entry fee. Fails if the event is not open or the caller is already registered.

---

#### `submit-preferences`

Records the caller's vote for every preference category in one atomic transaction. The caller must be registered and must not have voted previously. The `votes` list must contain exactly one entry per defined category, in category-index order. Each entry is the zero-based option index the participant selects.

```
(submit-preferences (event-id uint) (votes (list 4 uint)))
=> (response bool uint)
```

| Parameter  | Type         | Constraint                              | Description                               |
|------------|--------------|-----------------------------------------|-------------------------------------------|
| `event-id` | uint         | Must be open                            | Target event identifier                   |
| `votes`    | list(4) uint | Length must equal number of categories; each value < option-count for that category | One option index per category |

Returns `(ok true)` on success.

---

#### `finalize-event`

Closes the event, computes the majority-vote winning option for each category, persists the results, and transfers the full pool to the organizer. Only the organizer may call this function.

```
(finalize-event (event-id uint))
=> (response { winning-options: (list 4 uint), pool-disbursed: uint } uint)
```

| Parameter  | Type | Constraint     | Description             |
|------------|------|----------------|-------------------------|
| `event-id` | uint | Must be open   | Target event identifier |

Returns `(ok { winning-options, pool-disbursed })` on success. `winning-options` is a list of four uints representing the winning option index per category. Categories without votes or not defined default to index 0. `pool-disbursed` is the micro-STX amount sent to the organizer.

---

#### `cancel-event`

Marks the event as cancelled. Only the organizer may cancel, and only while the event is open. After cancellation, no further registrations or votes are accepted, and all participants may claim refunds.

```
(cancel-event (event-id uint))
=> (response bool uint)
```

| Parameter  | Type | Constraint   | Description             |
|------------|------|--------------|-------------------------|
| `event-id` | uint | Must be open | Target event identifier |

Returns `(ok true)` on success.

---

#### `claim-refund`

Transfers the caller's contributed entry fee back to them from the contract. Only valid when the event is in the CANCELLED state. Each participant may claim exactly once.

```
(claim-refund (event-id uint))
=> (response uint uint)
```

| Parameter  | Type | Constraint             | Description             |
|------------|------|------------------------|-------------------------|
| `event-id` | uint | Must be cancelled      | Target event identifier |

Returns `(ok refund-amount)` in micro-STX on success. Fails if the event is not cancelled, the caller is not registered, or a refund has already been claimed.

---

### Read-Only Functions

These functions do not modify state and are free to call.

#### `get-event`

Returns the full event record for a given event ID, or `none` if not found.

```
(get-event (event-id uint))
=> (optional { organizer, title, description, entry-fee, total-pool, participant-count, state, winning-options, created-at })
```

---

#### `get-event-count`

Returns the total number of events ever created (equal to the current nonce value).

```
(get-event-count)
=> uint
```

---

#### `get-preference-category`

Returns the name and option count for a specific category, or `none`.

```
(get-preference-category (event-id uint) (category-index uint))
=> (optional { name: (string-ascii 32), option-count: uint })
```

---

#### `get-category-count`

Returns the number of preference categories defined for an event.

```
(get-category-count (event-id uint))
=> uint
```

---

#### `get-option-tally`

Returns the current vote count for a specific option within a category. Returns `u0` if no votes have been cast.

```
(get-option-tally (event-id uint) (category-index uint) (option-index uint))
=> uint
```

---

#### `get-participant`

Returns the registration record for a given participant, or `none` if not registered.

```
(get-participant (event-id uint) (participant principal))
=> (optional { amount-contributed: uint, has-voted: bool, refund-claimed: bool })
```

---

#### `get-participant-vote`

Returns the option index chosen by a participant for a specific category, or `none` if no vote has been recorded.

```
(get-participant-vote (event-id uint) (participant principal) (category-index uint))
=> (optional { chosen-option: uint })
```

---

#### `is-registered`

Returns `true` if the given principal is registered for the event, `false` otherwise.

```
(is-registered (event-id uint) (participant principal))
=> bool
```

---

### Error Codes

| Code | Constant                    | Description                                                         |
|------|-----------------------------|---------------------------------------------------------------------|
| u100 | `ERR-NOT-AUTHORIZED`        | Caller is not the organizer or does not have permission             |
| u101 | `ERR-EVENT-NOT-FOUND`       | No event exists with the given ID                                   |
| u102 | `ERR-EVENT-ALREADY-EXISTS`  | Reserved; event ID already in use                                   |
| u103 | `ERR-EVENT-NOT-OPEN`        | Operation requires event to be in OPEN state                        |
| u104 | `ERR-EVENT-NOT-FINALIZED`   | Operation requires event to be in FINALIZED state                   |
| u105 | `ERR-EVENT-CANCELLED`       | Operation not permitted on a CANCELLED event (used in claim-refund to confirm cancelled state) |
| u106 | `ERR-ALREADY-REGISTERED`    | Caller is already registered for this event                         |
| u107 | `ERR-NOT-REGISTERED`        | Caller is not registered for this event                             |
| u108 | `ERR-INVALID-PREFERENCE`    | Vote list length mismatch, or option index out of range             |
| u109 | `ERR-ALREADY-VOTED`         | Caller has already submitted preferences for this event             |
| u110 | `ERR-INSUFFICIENT-FUNDS`    | Caller does not have enough STX to pay the entry fee                |
| u111 | `ERR-INVALID-AMOUNT`        | Entry fee is below the minimum (1,000 micro-STX)                   |
| u112 | `ERR-TRANSFER-FAILED`       | STX transfer from caller to contract failed                         |
| u113 | `ERR-NO-REFUND-DUE`         | Refund already claimed, or contributed amount is zero               |
| u114 | `ERR-PAYOUT-FAILED`         | Pool disbursement to organizer failed                               |
| u115 | `ERR-INVALID-OPTION-COUNT`  | Category limit (4) reached, or option count is outside 2-5 range   |

---

## Deployment Guide

### Local Development with Clarinet

1. Install Clarinet following the [official guide](https://docs.hiro.so/clarinet/getting-started).

2. Start a local devnet:

```bash
cd EventChain_contract
clarinet integrate
```

3. Open the Clarinet console to interact with the contract directly:

```bash
clarinet console
```

4. In the console, call functions against the locally deployed contract:

```clarity
(contract-call? .EventChain create-event "Test Event" "Description" u10000000)
```

### Testnet Deployment

1. Configure your testnet account in `settings/Testnet.toml`. Add your deployer address and ensure it holds testnet STX (available from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet)).

2. Deploy to testnet:

```bash
clarinet deployments apply --testnet
```

3. Verify deployment by inspecting the contract on [Stacks Explorer (testnet)](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

1. Populate `settings/Mainnet.toml` with your mainnet deployer address. Ensure the account holds sufficient STX to cover the deployment transaction fee.

2. Generate the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated plan in `deployments/` and apply it:

```bash
clarinet deployments apply --mainnet
```

4. Confirm the deployment on [Stacks Explorer (mainnet)](https://explorer.hiro.so/).

### Post-Deployment Verification

After deployment, confirm the contract is live by calling a read-only function:

```bash
stacks-cli call-read-only-fn \
  --contract-address <DEPLOYER_ADDRESS> \
  --contract-name EventChain \
  --function-name get-event-count \
  --network mainnet
```

---

## Security Notes

### Checks-Effects-Interactions Pattern

The `claim-refund` function updates the participant's `refund-claimed` flag to `true` before executing the STX transfer. This ordering prevents re-entrancy-style double-claim attacks. The same principle is applied throughout: state is always updated before any external transfers.

### Organizer Trust Model

The organizer has unilateral authority to finalize or cancel the event at any time while it is open. There is no time-lock or participant quorum requirement. Participants should evaluate organizer trustworthiness before registering, since:

- The organizer receives the full pool upon finalization regardless of participation rate.
- The organizer can cancel and trigger refunds at any point, but this is a voluntary action.
- There is no mechanism for participants to force finalization or cancellation if the organizer is inactive.

### Entry Fee Minimum

The contract enforces a minimum entry fee of 1,000 micro-STX (0.001 STX) to deter spam event creation and ensure meaningful economic participation.

### Bounded Data Structures

All list and map structures have explicit upper bounds enforced at the contract level: a maximum of four preference categories per event and a maximum of five options per category. The `winning-option` private function evaluates exactly five option slots regardless of the declared option count, using the `option-count` field to gate comparisons. Unused slots always have a tally of zero and cannot win over an option with at least one vote.

### No Admin Backdoor

The `CONTRACT-OWNER` constant is defined but is not used to grant any special privileges in the current version. All privileged operations are scoped to the individual event organizer. There is no global admin override.

### Vote Immutability

Once a participant submits preferences, the `has-voted` flag is set and cannot be cleared. Votes cannot be changed or retracted. This ensures vote integrity throughout the event lifecycle.

### Refund Availability

Refunds are only available when the event state is `CANCELLED` (u3). A finalized event (state u2) does not permit refunds. Participants should be aware that once the organizer finalizes the event, the pool is irrevocably disbursed to the organizer.

### On-Chain Transparency

All vote tallies are publicly readable via `get-option-tally` at any time during and after the event. The winning options are permanently recorded in the event map after finalization. This provides full auditability of the preference aggregation outcome.
