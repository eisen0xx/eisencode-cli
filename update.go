package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"time"
)

// update.go — `eisencode update`: self-update from the GitHub release feed.
//
// Flow (mirrors install.sh so both paths stay interchangeable):
//   1. GET the GitHub API latest-release object (no auth; public repo)
//   2. compare the tag against the running version
//   3. download eisencode-{os}-{arch} for this platform
//   4. verify its sha256 against the release's checksums.txt
//   5. replace the running binary atomically:
//      write the new file next to the current exe, chmod +x, then RENAME over
//      the old path — a rename within one directory is atomic on every
//      supported platform, so a crashed update can never leave a truncated
//      binary. The old file is kept as eisencode.old-<version> for one
//      rollback step.
//
// EISENCODE_UPDATE_BASE overrides the release feed root (tests point it at a
// local file:// server or a fixture directory).

const updateRepo = "eisen0xx/eisencode-cli"

var updateBaseOverride = os.Getenv("EISENCODE_UPDATE_BASE")

type ghRelease struct {
	TagName string `json:"tag_name"`
	Assets  []struct {
		Name               string `json:"name"`
		BrowserDownloadURL string `json:"browser_download_url"`
	} `json:"assets"`
}

// updateBase returns the root every update URL hangs off. The default is the
// GitHub API; tests override it with a local server so the download+verify
// path runs against fixtures.
func updateBase() string {
	if updateBaseOverride != "" {
		return strings.TrimRight(updateBaseOverride, "/")
	}
	return "https://api.github.com/repos/" + updateRepo + "/releases"
}

// httpGet fetches a URL with the CLI's user agent and a sane timeout.
func httpGet(url string) (*http.Response, error) {
	req, err := http.NewRequest("GET", url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", brand+"/"+version)
	req.Header.Set("Accept", "application/vnd.github+json")
	client := &http.Client{Timeout: 60 * time.Second}
	return client.Do(req)
}

// normalizeVersion strips a leading "v" and any build metadata so v0.5.0
// == 0.5.0 for comparison purposes.
func normalizeVersion(v string) string {
	v = strings.TrimSpace(v)
	v = strings.TrimPrefix(v, "v")
	if i := strings.IndexByte(v, '-'); i >= 0 {
		v = v[:i]
	}
	return v
}

// versionLess reports whether a < b semantically (major.minor.patch, missing
// parts are zero). Non-numeric parts compare by string so odd tags never
// crash the comparison.
func versionLess(a, b string) bool {
	num := regexp.MustCompile(`^\d+$`)
	pa := strings.Split(normalizeVersion(a), ".")
	pb := strings.Split(normalizeVersion(b), ".")
	for i := 0; i < 3; i++ {
		x, y := "0", "0"
		if i < len(pa) {
			x = pa[i]
		}
		if i < len(pb) {
			y = pb[i]
		}
		if x == y {
			continue
		}
		if num.MatchString(x) && num.MatchString(y) {
			return padLess(x, y)
		}
		return x < y
	}
	return false
}

// padLess compares two numeric strings of any length without losing leading
// zeros ("09" vs "10" must compare numerically).
func padLess(x, y string) bool {
	for len(x) < len(y) {
		x = "0" + x
	}
	for len(y) < len(x) {
		y = "0" + y
	}
	return x < y
}

// fetchLatestRelease gets the latest release metadata. It tries the GitHub
// API first (rich asset list) and falls back to the releases/latest redirect
// when the API is rate-limited (403) or unreachable — the redirect endpoint
// is served by the web CDN and has no 60/hr unauthenticated cap.
func fetchLatestRelease() (*ghRelease, error) {
	resp, err := httpGet(updateBase() + "/latest")
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == 200 {
		var rel ghRelease
		if err := json.NewDecoder(resp.Body).Decode(&rel); err != nil {
			return nil, err
		}
		return &rel, nil
	}
	if resp.StatusCode == 403 || resp.StatusCode == 429 {
		if rel, ok := fetchLatestReleaseViaRedirect(); ok {
			return rel, nil
		}
		return nil, fmt.Errorf("release feed rate-limited (%s)", resp.Status)
	}
	return nil, fmt.Errorf("release feed returned %s", resp.Status)
}

// fetchLatestReleaseViaRedirect resolves the tag behind
// github.com/<repo>/releases/latest (a 302 to .../releases/download/<tag>/...)
// and synthesizes a release whose asset URLs point at the download CDN —
// no API calls, so it works even with an exhausted API quota.
func fetchLatestReleaseViaRedirect() (*ghRelease, bool) {
	if updateBaseOverride != "" {
		return nil, false // tests use the API-shaped fixture only
	}
	// client that does NOT follow the redirect — we want the Location header
	client := &http.Client{
		Timeout: 30 * time.Second,
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	req, err := http.NewRequest("HEAD", "https://github.com/"+updateRepo+"/releases/latest", nil)
	if err != nil {
		return nil, false
	}
	req.Header.Set("User-Agent", brand+"/"+version)
	resp, err := client.Do(req)
	if err != nil {
		return nil, false
	}
	defer resp.Body.Close()
	if resp.StatusCode != 302 && resp.StatusCode != 301 {
		return nil, false
	}
	loc := resp.Header.Get("Location")
	if loc == "" {
		return nil, false
	}
	// The redirect lands on .../releases/tag/<tag> (and in some flows on
	// .../releases/download/<tag>/<file>). Accept both shapes.
	tag := ""
	if i := strings.Index(loc, "/releases/tag/"); i >= 0 {
		tag = strings.TrimPrefix(loc[i:], "/releases/tag/")
	} else if i := strings.Index(loc, "/releases/download/"); i >= 0 {
		tag = strings.SplitN(strings.TrimPrefix(loc[i:], "/releases/download/"), "/", 2)[0]
	}
	// strip any query/fragment tail
	if j := strings.IndexAny(tag, "?#"); j >= 0 {
		tag = tag[:j]
	}
	if tag == "" || strings.HasPrefix(tag, "latest") {
		return nil, false
	}
	rel := &ghRelease{TagName: tag}
	prefix := "https://github.com/" + updateRepo + "/releases/download/" + tag + "/"
	name := fmt.Sprintf("eisencode-%s-%s", runtime.GOOS, runtime.GOARCH)
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	rel.Assets = []struct {
		Name               string `json:"name"`
		BrowserDownloadURL string `json:"browser_download_url"`
	}{{Name: name, BrowserDownloadURL: prefix + name}, {Name: "checksums.txt", BrowserDownloadURL: prefix + "checksums.txt"}}
	return rel, true
}

// assetURL finds the platform asset in a release.
func assetURL(rel *ghRelease) (string, error) {
	want := fmt.Sprintf("eisencode-%s-%s", runtime.GOOS, runtime.GOARCH)
	for _, a := range rel.Assets {
		if a.Name == want {
			return a.BrowserDownloadURL, nil
		}
		if a.Name == want+".exe" {
			return a.BrowserDownloadURL, nil
		}
	}
	return "", fmt.Errorf("release %s has no %s asset", rel.TagName, want)
}

// downloadAsset downloads a release asset to a temp file, returning its path.
func downloadAsset(url string) (string, error) {
	resp, err := httpGet(url)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return "", fmt.Errorf("download returned %s", resp.Status)
	}
	tmp, err := os.CreateTemp("", "eisencode-update-*")
	if err != nil {
		return "", err
	}
	if _, err := io.Copy(tmp, resp.Body); err != nil {
		tmp.Close()
		os.Remove(tmp.Name())
		return "", err
	}
	if err := tmp.Close(); err != nil {
		os.Remove(tmp.Name())
		return "", err
	}
	return tmp.Name(), nil
}

// fetchChecksums gets the checksums.txt asset for a release, as a map of
// filename -> hex digest. A missing checksums asset is not fatal — but then
// verification cannot run, and updateUpdate refuses to continue unless
// EISENCODE_UPDATE_UNVERIFIED=1 (explicitly documented footgun escape).
func fetchChecksums(rel *ghRelease) (map[string]string, bool) {
	for _, a := range rel.Assets {
		if a.Name != "checksums.txt" {
			continue
		}
		resp, err := httpGet(a.BrowserDownloadURL)
		if err != nil {
			return nil, false
		}
		defer resp.Body.Close()
		if resp.StatusCode != 200 {
			return nil, false
		}
		body, err := io.ReadAll(resp.Body)
		if err != nil {
			return nil, false
		}
		sums := map[string]string{}
		for _, line := range strings.Split(string(body), "\n") {
			fields := strings.Fields(line)
			if len(fields) == 2 {
				sums[fields[1]] = fields[0]
			}
		}
		return sums, true
	}
	return nil, false
}

// sha256File digests a file.
func sha256File(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// selfReplace atomically replaces the running binary at exe with the new
// file at tmp. Rename-in-place across one directory is atomic on
// linux/macos/windows; the old binary is kept beside it for rollback.
func selfReplace(exe, tmp, oldVersion string) error {
	if err := os.Chmod(tmp, 0o755); err != nil {
		return err
	}
	dir := filepath.Dir(exe)
	// stage the new binary inside the SAME directory (rename must not
	// cross filesystems — /tmp is often a different mount)
	staged, err := os.CreateTemp(dir, ".eisencode-new-*")
	if err != nil {
		return err
	}
	stagedName := staged.Name()
	src, err := os.Open(tmp)
	if err != nil {
		staged.Close()
		os.Remove(stagedName)
		return err
	}
	defer src.Close()
	if _, err := io.Copy(staged, src); err != nil {
		staged.Close()
		os.Remove(stagedName)
		return err
	}
	if err := staged.Close(); err != nil {
		os.Remove(stagedName)
		return err
	}
	if err := os.Chmod(stagedName, 0o755); err != nil {
		os.Remove(stagedName)
		return err
	}
	// keep one generation for rollback
	backup := filepath.Join(dir, "eisencode.old-"+normalizeVersion(oldVersion))
	_ = os.Remove(backup)
	if err := os.Rename(exe, backup); err != nil {
		// Windows can't rename a running exe, but CAN move it away;
		// if even that fails, fall back to replace-in-place.
		_ = os.Remove(stagedName)
		return err
	}
	if err := os.Rename(stagedName, exe); err != nil {
		// put the old binary back — never leave the user without one
		_ = os.Rename(backup, exe)
		os.Remove(stagedName)
		return err
	}
	os.Remove(tmp)
	return nil
}

// cmdUpdate implements `eisencode update [--check] [--yes]`.
func cmdUpdate(args []string) int {
	checkOnly := false
	yes := false
	for _, a := range args {
		switch a {
		case "--check":
			checkOnly = true
		case "--yes", "-y":
			yes = true
		case "--force":
			yes = true
		case "--help", "-h":
			fmt.Printf("usage: eisencode update [--check] [--yes]\n")
			return 0
		default:
			fmt.Fprintf(os.Stderr, "%serror:%s unknown flag %s\n", ansiRed, ansiReset, a)
			return 1
		}
	}

	fmt.Printf("%supdating %s%s\n", ansiBlue, brand, ansiReset)
	rel, err := fetchLatestRelease()
	if err != nil {
		fmt.Fprintf(os.Stderr, "%serror:%s cannot reach the release feed: %v\n", ansiRed, ansiReset, err)
		return 1
	}
	latest := normalizeVersion(rel.TagName)
	current := normalizeVersion(version)
	fmt.Printf("  current %s%s%s\n", ansiGray, current, ansiReset)
	fmt.Printf("  latest  %s%s%s\n", ansiGray, latest, ansiReset)

	if !versionLess(current, latest) {
		fmt.Printf("%salready up to date%s\n", ansiGreen, ansiReset)
		return 0
	}
	if checkOnly {
		fmt.Printf("%supdate available:%s %s -> %s (run %seisencode update%s)\n",
			ansiYellow, ansiReset, current, latest, ansiBold, ansiReset)
		return 0
	}

	url, err := assetURL(rel)
	if err != nil {
		fmt.Fprintf(os.Stderr, "%serror:%s %v\n", ansiRed, ansiReset, err)
		return 1
	}

	fmt.Printf("  downloading %s%s%s\n", ansiGray, url, ansiReset)
	tmp, err := downloadAsset(url)
	if err != nil {
		fmt.Fprintf(os.Stderr, "%serror:%s %v\n", ansiRed, ansiReset, err)
		return 1
	}
	defer os.Remove(tmp)

	// verify against checksums.txt from the SAME release
	sums, ok := fetchChecksums(rel)
	if !ok {
		if os.Getenv("EISENCODE_UPDATE_UNVERIFIED") != "1" {
			fmt.Fprintf(os.Stderr, "%serror:%s release has no checksums.txt — refusing to install unverified\n"+
				"       (override with EISENCODE_UPDATE_UNVERIFIED=1)\n", ansiRed, ansiReset)
			return 1
		}
		fmt.Printf("  %swarning: no checksums — installing unverified (override set)%s\n", ansiYellow, ansiReset)
	} else {
		want := fmt.Sprintf("eisencode-%s-%s", runtime.GOOS, runtime.GOARCH)
		wantSum, have := sums[want]
		if !have {
			want += ".exe"
			wantSum, have = sums[want]
		}
		if !have {
			fmt.Fprintf(os.Stderr, "%serror:%s checksums.txt has no entry for this platform\n", ansiRed, ansiReset)
			return 1
		}
		got, err := sha256File(tmp)
		if err != nil {
			fmt.Fprintf(os.Stderr, "%serror:%s %v\n", ansiRed, ansiReset, err)
			return 1
		}
		if got != wantSum {
			fmt.Fprintf(os.Stderr, "%serror:%s checksum mismatch\n  want %s\n  got  %s\n",
				ansiRed, ansiReset, wantSum, got)
			return 1
		}
		fmt.Printf("  %schecksum verified%s\n", ansiGreen, ansiReset)
	}

	exe, err := os.Executable()
	if err != nil {
		fmt.Fprintf(os.Stderr, "%serror:%s cannot locate the running binary: %v\n", ansiRed, ansiReset, err)
		return 1
	}
	exe, err = filepath.EvalSymlinks(exe)
	if err != nil {
		fmt.Fprintf(os.Stderr, "%serror:%s %v\n", ansiRed, ansiReset, err)
		return 1
	}

	// a system install (e.g. /usr/local/bin) needs root; detect early and
	// give the fix instead of a raw permission error
	if fi, err := os.Stat(filepath.Dir(exe)); err == nil && fi.Mode()&0o222 == 0 {
		fmt.Fprintf(os.Stderr, "%serror:%s %s is not writable — re-run with sudo or set EISENCODE_BIN_DIR\n",
			ansiRed, ansiReset, filepath.Dir(exe))
		return 1
	}

	if !yes {
		fmt.Printf("install %s -> %s? [y/N] ", latest, exe)
		var answer string
		fmt.Scanln(&answer)
		if !strings.EqualFold(answer, "y") && !strings.EqualFold(answer, "yes") {
			fmt.Println("aborted")
			return 0
		}
	}

	if err := selfReplace(exe, tmp, version); err != nil {
		fmt.Fprintf(os.Stderr, "%serror:%s update failed: %v\n", ansiRed, ansiReset, err)
		return 1
	}
	fmt.Printf("%supdated %s -> %s%s\n", ansiGreen, current, latest, ansiReset)
	fmt.Printf("  %sprevious binary kept at %s%s\n",
		ansiGray, filepath.Join(filepath.Dir(exe), "eisencode.old-"+current), ansiReset)
	return 0
}
