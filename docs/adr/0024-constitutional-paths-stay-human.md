# ADR-0024: Constitutional paths stay human-owned

- Status: Accepted
- Date: 2026-12-12

In the context of AME's agents writing most of AME's own code, facing the risk that a self-authored PR loosens AME's own governance, we decided to protect the constitutional paths (upper layers, the provenance pipeline, the widening App, secrets rules and the judge itself) with CODEOWNERS and branch protection requiring the owner's review, so agents may propose changes there but never merge them, and against trusting review by another agent or a model gate, to achieve governance that AME can't weaken by itself, accepting that changes on those paths stay bottlenecked on the owner.

## Note (2026-12-13): the owner's review and the author are one account

Under the PDR-0011 amendment, user-a writes `ame` pull requests, and the owner also reviews as user-a. GitHub doesn't let a pull request's author approve it, so a required code owner review can't pass. Until AME's agents push under their own GitHub App, `main` requires no approvals. The owner merges from outside the boxes, and the merge guard hook stops agents from merging.

## Note (2026-12-14): a proposed fix

ADR-0027 proposes that agents push through an AME GitHub App. The App is then the PR author, so the owner's review as user-a can count as the code owner review again.
