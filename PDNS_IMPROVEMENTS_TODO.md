# PowerDNS Provider - Known Issues and Improvements TODO

**Created**: 2025-11-07
**Branch**: feature/pdns-create-disabled
**Commit**: 4d8ad5ff

## Known Issues & Test Cases Required

### 1. ⚠️ UPDATE Logic with `--pdns-create-disabled=true`
**Priority**: HIGH  
**Status**: NEEDS TESTING

**Problem Description**:
When a DNS record needs to be updated (e.g., IP address change):
- Current implementation uses REPLACE operation for all updates
- With `CreateDisabled=true`, the new record will be created with `disabled: true`
- This means:
  - Old record: `example.com A 1.2.3.4 (disabled: false)` 
  - New record: `example.com A 5.6.7.8 (disabled: true)`
  - **Result**: Old record deleted, new record created but NOT VISIBLE (requires manual approval)
  - **Impact**: Service downtime until admin manually enables the record

**What Needs to Be Tested**:
- [ ] Verify actual PowerDNS API behavior when REPLACE is used with `disabled: true`
- [ ] Check if old RRSet is deleted before new one is applied
- [ ] Measure actual DNS propagation timing
- [ ] Determine if there's a brief window where DNS is broken
- [ ] Check if PowerDNS atomically replaces RRSets or if it's two operations

**Potential Solutions for v1.1+**:
- **Option A**: Document this as expected behavior - require manual re-approval for IP changes
- **Option B**: Add temporary GRACE PERIOD flag - keep old record enabled for X seconds while new is disabled
- **Option C**: Add `--pdns-create-disabled-only-initial` flag - only disable on first creation, not on updates
- **Option D**: Keep old record enabled during update - requires custom logic, complex

**Test Environment Required**:
- PowerDNS test instance with some existing records
- Service with changing IP address
- DNS client to verify resolution timing
- PowerDNS admin UI to track state changes

---

### 2. ⚠️ `--pdns-ignore-disabled-status` Behavior During UPDATE
**Priority**: HIGH  
**Status**: NEEDS TESTING

**Problem Description**:
When `IgnoreDisabledStatus=true` is set, the `convertRRSetToEndpoints()` function includes disabled records.
But we need to verify:

**What Needs to Be Tested**:
- [ ] If external-DNS reads a disabled record from PowerDNS, does it correctly match it with Kubernetes resource?
- [ ] When updating a record, does it correctly REPLACE the old disabled record?
- [ ] Are there any edge cases with multiple disabled records for the same endpoint?
- [ ] What happens if admin manually adds a disabled record that matches Kubernetes resource?

**Potential Issues**:
- Multiple disabled records with same name/type might cause confusion in matching logic
- Update logic might not correctly identify which disabled record to replace
- Could lead to orphaned disabled records

**Test Cases Needed**:
```yaml
Scenario 1: Create disabled, update IP while disabled
- Create record: example.com A 1.2.3.4 (disabled: true)
- Wait for admin approval - MANUALLY change to enabled
- Update in Kubernetes: IP changes to 5.6.7.8
- Verify: Does external-DNS correctly replace the enabled record with new disabled record?

Scenario 2: Rollback of IP change
- Record is at 1.2.3.4 (enabled)
- IP changes to 5.6.7.8, creates disabled record
- IP rolls back to 1.2.3.4
- Verify: Does external-DNS handle the multiple records with same IP?

Scenario 3: Multiple disabled records
- Manually create disabled record: example.com A 9.9.9.9
- external-DNS creates: example.com A 5.6.7.8 (disabled)
- Verify: Does external-DNS correctly manage only its own record?
```

---

### 3. ⚠️ Record Matching Logic with `IgnoreDisabledStatus=true`
**Priority**: MEDIUM  
**Status**: NEEDS CODE REVIEW

**Problem Description**:
In `convertRRSetToEndpoints()`, when reading records with `IgnoreDisabledStatus=true`:

```go
if !record.Disabled || p.client.(*PDNSAPIClient).ignoreDisabledStatus {
    targets = append(targets, record.Content)
}
```

This logic treats all records (enabled and disabled) as visible targets.
**Question**: What if RRSet has BOTH enabled and disabled records with SAME content?

**Example**:
```
RRSet: example.com A
  - Content: 1.2.3.4 (disabled: true)
  - Content: 1.2.3.4 (disabled: false)  <- duplicate, one enabled one disabled
```

**What Needs to Be Tested**:
- [ ] Can PowerDNS API even create duplicate records with different disabled status?
- [ ] If yes, would this cause external-DNS to see duplicate targets?
- [ ] Would this cause unwanted updates/conflicts?

---

### 4. ⚠️ Type Casting Safety
**Priority**: MEDIUM  
**Status**: NEEDS REVIEW

**Code Location**: `provider/pdns/pdns.go:277` and `provider/pdns/pdns.go:338`

**Issue**:
```go
p.client.(*PDNSAPIClient).ignoreDisabledStatus
p.client.(*PDNSAPIClient).createDisabled
```

**Problem**:
- We're type-asserting `p.client` as `PDNSAPIClient` directly in method
- If client is nil or wrong type, this panics
- Better approach: use interface field access or safe cast with check

**What Needs to Be Done**:
- [ ] Add safe type casting with error handling
- [ ] Or: Store createDisabled and ignoreDisabledStatus directly in PDNSProvider struct instead of PDNSAPIClient
- [ ] Add unit tests to verify type safety

**Suggested Fix for v1.1**:
```go
// In PDNSProvider struct instead of PDNSAPIClient
type PDNSProvider struct {
    provider.BaseProvider
    client               PDNSAPIProvider
    createDisabled       bool  // Move from PDNSAPIClient
    ignoreDisabledStatus bool  // Move from PDNSAPIClient
}
```

---

### 5. 🔍 Logging & Debugging
**Priority**: LOW  
**Status**: ENHANCEMENT

**What's Missing**:
- [ ] No debug log when a record is created with `disabled: true`
- [ ] No debug log when `IgnoreDisabledStatus` filters are applied
- [ ] No visibility into which records are being treated differently

**Suggested Improvements**:
```go
// In ConvertEndpointsToZones when setting Disabled=true
if p.client.(*PDNSAPIClient).createDisabled && changetype == PdnsReplace {
    record.Disabled = true
    log.Debugf("Setting record %s type %s to disabled=true per CreateDisabled flag", rr.Name, rr.Type_)
}

// In convertRRSetToEndpoints when ignoring disabled status
if p.client.(*PDNSAPIClient).ignoreDisabledStatus {
    log.Debugf("IgnoreDisabledStatus enabled: including %d disabled records in endpoints", len(disabledRecords))
}
```

---

### 6. 🔍 Integration with `--dry-run`
**Priority**: LOW  
**Status**: NEEDS VERIFICATION

**Question**:
Current code already rejects dry-run:
```go
if config.DryRun {
    return nil, errors.New("PDNS Provider does not currently support dry-run")
}
```

**But With New Flags**:
- [ ] Should we support dry-run for `CreateDisabled` feature?
- [ ] Dry-run could be useful to show what records would be created as disabled
- [ ] Feature enhancement for v1.1+

---

## Environment Variable Support

**Verified** ✅
- `EXTERNAL_DNS_PDNS_CREATE_DISABLED=true`
- `EXTERNAL_DNS_PDNS_IGNORE_DISABLED_STATUS=true`

Kingpin framework automatically converts `--pdns-*` flags to `EXTERNAL_DNS_PDNS_*` env vars.

**Needs Testing**:
- [ ] Verify env vars actually work in practice
- [ ] Test combination of CLI flags and env vars (which takes precedence?)

---

## Documentation Gaps

### 1. ⚠️ Deployment Examples
**What's Missing**:
- [ ] Example deployment with `--pdns-create-disabled=true`
- [ ] Example with both flags enabled
- [ ] Example showing manual approval workflow

**Suggested Addition to docs/tutorials/pdns.md**:
```yaml
# Example: Records require manual approval before going live
apiVersion: apps/v1
kind: Deployment
metadata:
  name: external-dns
spec:
  template:
    spec:
      containers:
      - name: external-dns
        args:
        - --provider=pdns
        - --pdns-server=http://powerdns:8081
        - --pdns-api-key=YOUR_API_KEY
        - --pdns-create-disabled=true
        - --pdns-ignore-disabled-status=true
        # Records will be created with disabled: true
        # Admin must enable them in PowerDNS UI before they become public
```

### 2. ⚠️ Workflow Documentation
**What's Missing**:
- [ ] Step-by-step workflow for manual approval process
- [ ] PowerDNS API examples for enabling records
- [ ] curl examples for testing

---

## Performance Considerations

### 1. 🔍 Additional Type Casting Overhead
**Impact**: MINIMAL

When `IgnoreDisabledStatus=true`, we do type cast for each record:
```go
p.client.(*PDNSAPIClient).ignoreDisabledStatus
```

This happens for every record in `convertRRSetToEndpoints()`.

**Optimization for v1.1**:
- [ ] Move fields to PDNSProvider to avoid repeated type casting
- [ ] Benchmark before/after if needed

---

## Testing Checklist

- [ ] Unit tests for `ConvertEndpointsToZones()` with `CreateDisabled=true`
- [ ] Unit tests for `convertRRSetToEndpoints()` with `IgnoreDisabledStatus=true`
- [ ] Integration test with mock PowerDNS API
- [ ] End-to-end test with real PowerDNS instance
- [ ] Test IP update scenario
- [ ] Test rollback scenario
- [ ] Test env var parsing
- [ ] Test flag combinations
- [ ] Test backward compatibility (defaults=false)

---

## Future Enhancements (v1.1+)

### 1. Per-Zone Configuration
**Status**: DEFERRED (User decided not needed for v1)
- Allow different `CreateDisabled` setting per zone
- Could use zone labels or separate config file

### 2. Grace Period for Updates
**Status**: RESEARCH NEEDED
- Automatically enable record after X seconds if not manually changed
- Solves the UPDATE downtime problem

### 3. Dry-Run Support
**Status**: ENHANCEMENT
- Implement dry-run to show what would be disabled
- Currently blocked in code

### 4. Admin Notification Webhook
**Status**: FEATURE REQUEST
- Webhook notification when new disabled record created
- Alerts admin to approve record

### 5. Custom TTL for Disabled Records
**Status**: FEATURE REQUEST
- Allow different TTL for disabled vs enabled records
- Could help with migration scenarios

---

## References

- PowerDNS API Documentation: https://doc.powerdns.com/authoritative/http-api/zone.html#record
- PowerDNS RRSet/Record model: https://doc.powerdns.com/authoritative/http-api/zone.html#rrset
- external-dns Contributing Guide: docs/contributing/
- Conventional Commits: https://www.conventionalcommits.org/

---

## Notes for Next Developer

- **High Priority Issues**: Items 1, 2, 3 require practical testing
- **Type Safety**: Item 4 should be fixed in v1.1 regardless of testing results
- **Testing Environment**: Set up PowerDNS sandbox before starting testing
- **Backward Compatibility**: All changes are backward compatible (defaults=false)
- **No Breaking Changes**: Existing users won't see any behavior change
