# __PROJECT_NAME__

Application ID: `__APP_ID__`

`app` owns dependency wiring. The Todo feature contains three layers:

- `presentation` observes and renders state, and submits user intents.
- `domain` declares the task model and repository contract.
- `data` implements the repository and owns persistence.

The sample has one task and saves completion on the device. To add shared lists,
keep local reads in the repository and add a durable queue of changes alongside
the task records. Store task updates and queue entries in one transaction.
A session-scoped sync service can replay the queue against your backend using
operation IDs and task versions. Keep platform persistence and network types out
of the repository contract.
