package trivy_test

import rego.v1

import data.trivy

report(vulns) := {
	"SchemaVersion": 2,
	"ArtifactName": "ghcr.io/example/app@sha256:abc",
	"Results": [{"Target": "debian", "Vulnerabilities": vulns}],
}

vuln(id, sev, fixed) := {
	"VulnerabilityID": id,
	"PkgName": "libexample",
	"InstalledVersion": "1.0",
	"Severity": sev,
	"FixedVersion": fixed,
}

test_clean_report_passes if {
	count(trivy.deny) == 0 with input as report([])
}

test_null_vulnerabilities_passes if {
	count(trivy.deny) == 0 with input as report(null)
}

test_high_is_not_denied_here if {
	count(trivy.deny) == 0 with input as report([vuln("CVE-1", "HIGH", "1.1")])
}

# T3 (once an old base image has a fixable CRITICAL)
test_fixable_critical_denied if {
	some msg in trivy.deny with input as report([vuln("CVE-2", "CRITICAL", "1.1")])
	contains(msg, "CVE-2")
}

test_unfixable_critical_warns_only if {
	inp := report([vuln("CVE-3", "CRITICAL", "")])
	count(trivy.deny) == 0 with input as inp
	count(trivy.warn) == 1 with input as inp
}

test_empty_input_fails_closed if {
	count(trivy.deny) > 0 with input as {}
}
