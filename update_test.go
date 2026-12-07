package main

import "testing"

// The update flow turns on versionLess/normalizeVersion — these tests pin
// the semantics (v-prefixes tolerated, missing parts are zero, numeric
// not lexicographic, pre-release suffixes stripped) so a comparison bug
// can never silently ship a downgrade or a false "up to date".

func TestNormalizeVersion(t *testing.T) {
	cases := map[string]string{
		"0.6.3":        "0.6.3",
		"v0.6.3":       "0.6.3",
		"  v0.6.3\n":   "0.6.3",
		"v0.6.3-rc1":   "0.6.3",
		"0.6.3-beta.2": "0.6.3",
		"v1.0.0":       "1.0.0",
		"":             "",
		"v":            "",
		// only lowercase v is stripped — GitHub tags and build.sh both use
		// lowercase, and an uppercase tag would 404 on the release CDN long
		// before it reached a comparison
		"V0.6.3": "V0.6.3",
	}
	for in, want := range cases {
		if got := normalizeVersion(in); got != want {
			t.Errorf("normalizeVersion(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestVersionLess(t *testing.T) {
	less := [][2]string{
		{"0.5.3", "0.6.0"},
		{"0.5.3", "v0.6.0"}, // v-prefix must not break the comparison
		{"v0.5.3", "0.6.0"},
		{"0.6", "0.6.1"},    // missing parts are zero
		{"0.9.9", "0.10.0"}, // numeric, not lexicographic
		{"0.0.1", "0.0.2"},
	}
	for _, c := range less {
		if !versionLess(c[0], c[1]) {
			t.Errorf("versionLess(%q, %q) = false, want true", c[0], c[1])
		}
		if versionLess(c[1], c[0]) {
			t.Errorf("versionLess(%q, %q) = true, want false (asymmetry)", c[1], c[0])
		}
	}
	equal := [][2]string{
		{"0.6.3", "0.6.3"},
		{"v0.6.3", "0.6.3"},    // the exact case the doctor row got wrong pre-0.6.1
		{"0.6.3-rc1", "0.6.3"}, // pre-release suffixes normalize away: an rc
		{"0.6", "0.6.0"},       // build never claims to be ahead of its release
	}
	for _, c := range equal {
		if versionLess(c[0], c[1]) || versionLess(c[1], c[0]) {
			t.Errorf("versionLess(%q, %q) should be false both ways", c[0], c[1])
		}
	}
}

func TestPadLess(t *testing.T) {
	if !padLess("09", "10") {
		t.Error(`padLess("09", "10") = false, want true — leading zeros must compare numerically`)
	}
	if padLess("10", "09") {
		t.Error(`padLess("10", "09") = true, want false`)
	}
	if !padLess("9", "10") {
		t.Error(`padLess("9", "10") = false, want true — different lengths must compare numerically`)
	}
	if padLess("10", "10") {
		t.Error(`padLess("10", "10") = true, want false — equal values are not less`)
	}
}
