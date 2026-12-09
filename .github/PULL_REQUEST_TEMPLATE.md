## Summary

Describe what this PR changes and why.

## Checklist

- [ ] Built cleanly with warnings treated as errors (`./scripts/test.sh`)
- [ ] Sanitizer matrix passes (`./scripts/test.sh all` — ASan + UBSan + TSan)
- [ ] Hardened release build & 22 security checks pass (`./scripts/bundle.sh && ./scripts/security_checks.sh`)
- [ ] Localization keys stay in 100% parity between `en.lproj` and `tr.lproj`
- [ ] Zero network frameworks, zero global keyboard taps, zero `print`/`NSLog` calls introduced in `Sources/`
