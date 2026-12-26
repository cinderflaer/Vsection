## What and why

<!-- What this changes and the problem it solves. Link an issue if there is one. -->

## What I ran

<!-- Tests and harnesses you ran, on which kernel/platform, and what you did not run. -->

- [ ] A reduced case that fails before and passes after
- [ ] `blood check && blood lint`
- [ ] `blood build venesection.main --release --opt 3 -o target/venesection && VENESECTION_BIN="$PWD/target/venesection" blood test`
