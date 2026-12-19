# Privacy Policy (Draft)

This document is a product draft for CarviGym deployments and must be reviewed by legal counsel before public/commercial launch.

## Data CarviGym may process

Depending on configuration and features used:

- account data (username, email, display name, profile image)
- training data (workouts, sets, routines, programs, progress, PRs)
- wellness/body metrics entered by the user
- social/chat/coach interactions
- organization/B2B membership and attendance data
- technical/security data (sessions, tokens, logs, device/server metadata)

## Purpose

- provide authentication and account access
- store and display training/wellness history
- operate social, coaching, ranking and organization features
- secure the service (abuse prevention, audit, incident response)
- export/delete user data when requested

## Storage and security

CarviGym includes technical controls such as password hashing, token rotation/revocation, request validation, upload sanitization and access controls. No system is guaranteed secure; operators must configure secrets, TLS, backups, access control and infrastructure securely.

## User rights / GDPR requests

The API includes endpoints for data export and account deletion (`/api/users/me/export`, `DELETE /api/users/me`). Deployment operators are responsible for legal notices, response workflows, retention policy and processor/subprocessor disclosures.

## Third-party services

If AI coach/provider integrations are enabled (e.g. OpenAI-compatible providers), prompts/context sent to those providers are subject to the provider's terms and privacy policy. Configure only providers you trust.

## Contact

Define a privacy contact email/address before public release.
