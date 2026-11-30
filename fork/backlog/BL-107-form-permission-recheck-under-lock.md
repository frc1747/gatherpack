# BL-107: Form actions don't re-check permission once they hold the response lock

| | |
|---|---|
| Kind | upstream gap (hardening) |
| Priority | low (needs an admin's change to land within one request) |
| Status | started (feature/forms) |
| Added | 2026-11-30 |
| Upstream base checked | `3d5ce8f96` |
| Planned branch | `feature/forms` |
| Upstream issue / PR | none yet |

## Summary

Found by the Gemini review of task 527 (BL-087, forms), round 3. After 527, Save re-checks permission once it holds the response lock. The other form actions still check only when the request starts:

- **Submit, discard, withdraw and sign** check permission before taking the response lock and never again. When an admin closes the form, turns off "Allow updates", removes the subject from the audience or revokes a signing grant while one of these requests is in flight, the request still goes through. A Submit then lands as a late entry on a closed form; a withdrawal goes through with updates turned off. `FormSubmission#sign!` also works out the signing role before the lock.
- **Question-level permission** (`FormAccess#question_writable?`, used by `assign_answers` and `submit!`) uses the form as the controller first loaded it, even in Save, where the form-level re-check uses the re-read form. A change to the form's respond permission made in the same moment can let a grant holder write a question that's now narrower than the form.

The window is one request's time between its permission check and taking the lock. Upstream has the same pattern on these actions.

## Fix

In each form action, rebuild `FormAccess` from the form and subject re-read under the response lock, and re-authorize before changing anything (as `update` does after 527). Use that re-read access for question permissions and signing roles. Tests: for each action, the permission changes between load and lock -> refused, nothing changed, no hooks.
