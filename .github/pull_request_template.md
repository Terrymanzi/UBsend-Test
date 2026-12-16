## What and why
<!-- One or two sentences. Link the ticket. -->

## How was it tested
- [ ] CI is green (validate / plan)
- [ ] Rolled out to **test** and checked (if it changes runtime behaviour)

## Risk and rollback
- Blast radius: <!-- test only / prod web / prod data / network -->
- Rollback: <!-- revert this PR / kubectl rollout undo / restore from backup -->

## Checklist
- [ ] No secrets, keys or connection strings in this diff
- [ ] Terraform plan reviewed (no unexpected destroys)
- [ ] Docs/runbook updated if operations change
