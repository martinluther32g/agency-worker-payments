
A decentralized payment distribution system that handles worker compensation and agency commission calculations on the Stacks blockchain. This contract automates the payment flow between clients, workers, and agencies, ensuring fair commission splits upon job completion.

## Overview

The Agency-Worker Payments contract manages job assignments, payment escrow, and automatic commission distribution. When a client posts a job, funds are held in escrow until the worker completes the task. Upon completion, the contract automatically distributes payments to both the worker and the agency based on predefined commission rates.

## Core Features

- **Job Posting & Escrow**: Clients create jobs with payment amounts locked in the contract
- **Worker Assignment**: Agencies assign qualified workers to available jobs
- **Automatic Commission Split**: Upon completion, payments are divided between worker and agency
- **Dispute Resolution**: Clients can dispute completed work within a specified timeframe
- **Payment Release**: Funds are automatically transferred after the dispute period expires
- **Job Status Tracking**: Complete lifecycle management from posting to payment

## Key Functions

### For Clients
- `create-job`: Post a new job with payment amount and worker requirements
- `dispute-job`: Challenge completed work quality during dispute window
- `cancel-job`: Cancel unassigned jobs and reclaim funds

### For Agencies
- `register-agency`: Register as a payment agent with commission rate
- `assign-worker`: Assign workers to open jobs
- `mark-completed`: Signal job completion and trigger payment distribution

### For Workers
- `register-worker`: Register as an available worker
- `accept-assignment`: Accept job assignment from agency
- `claim-payment`: Withdraw earned payments after completion

## Contract Configuration

- Commission rates: 5% - 30% (configurable per agency)
- Dispute window: 3 days after job completion
- Minimum job payment: 100 micro-STX
- Maximum concurrent jobs per worker: 5

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Node.js and npm

### Installation

```bash
# Clone and setup
cd agency-worker-payments

# Check contract syntax
clarinet check

# Run tests
npm test
```

## Project Structure

```
agency-worker-payments/
├── contracts/
│   └── agency-worker-payments.clar
├── tests/
├── settings/
├── docs/
├── Clarinet.toml
├── package.json
└── README.md
```

## Usage Example

1. Agency registers with 15% commission rate
2. Client creates job with 1000 STX payment
3. Agency assigns worker to job
4. Worker accepts and completes job
5. Contract automatically distributes: 850 STX to worker, 150 STX to agency

## Security Considerations

- All payments are held in escrow until job completion
- Only assigned workers can mark jobs as complete
- Clients have a dispute window to challenge work quality
- Commission rates are locked at registration to prevent manipulation

## License

MIT
