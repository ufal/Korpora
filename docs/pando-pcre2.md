# PCRE2 in pando: the only engine, or the fallback? (2026-12-09)

pando matches regexes with RE2 and falls back to `std::regex` for what RE2 can't compile (backreferences,
lookaround). `std::regex` runs on UTF-8 bytes, so in those patterns `.` is a byte: `[form="(.)\1"]` finds no Chinese
doubled word, and `/(.)\1/` matches 人 (E4 BA BA). [ufal/pando#2](https://github.com/ufal/pando/issues/2) asks for
PCRE2 in place of the `std::regex` fallback. This note measures the alternative too: PCRE2 as pando's only engine.

## How it was measured

pando applies a regex to every distinct value of an attribute (`PositionalAttr::positions_matching`), so the benchmark
does that: each pattern over a pando lexicon (`form.lex`), full match (`[form="…"]`) or partial (`/…/`), one thread.
Engines: RE2 2025-11-05 (UTF-8, as pando builds it), PCRE2 10.49 with `PCRE2_UTF | PCRE2_MATCH_INVALID_UTF`, interpreted
and JIT-compiled, and for the patterns RE2 rejects `std::regex` on bytes (pando today) and on UTF-32 (`std::wregex`).
Apple M3 Ultra, macOS 27.2. The code is in `~/Developer/pando-work/regex-bench/` (outside the repo).

Lexicons: all of UD 2.19 (3,128,728 forms, every script) and the Czech syn2025 sample (1,678,192 forms).

## Results

Milliseconds over the UD lexicon; the hit counts agree between engines except where noted.

| Pattern | match | RE2 | PCRE2 | PCRE2 JIT | std::regex (bytes) | std::wregex |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `.*ness` | full | 96 | 179 | 40 | | |
| `un.*` | full | 48 | 73 | 21 | | |
| `[A-Z][a-z]+` | full | 55 | 88 | 24 | | |
| `(?i)house` | full | 48 | 73 | 21 | | |
| `.*(ová\|ovi)` | full | 96 | 256 | 49 | | |
| `(the\|a\|an\|of\|in\|to\|and)` | full | 52 | 92 | 25 | | |
| `..` | full | 59 | 133 | 22 | | |
| `ization` | partial | 77 | 98 | 25 | | |
| `\p{Han}+` | full | 48 | 119 | 22 | | |
| `[^a-z]+` | full | 77 | 114 | 36 | | |
| `(?i).*straße.*` | full | 96 | 235 | 54 | | |
| `(.)\1` | full | — | 164 | 26 | 169 (**84 hits, not 498**) | 283 |
| `(.)\1` | partial | — | 759 | 122 | 1,734 (**375,200, not 426,515**) | 1,340 |
| `.*(\p{Han})\1.*` | full | — | 537 | 110 | error | error |
| `(?=.*a)(?=.*e).*` | full | — | 504 | 82 | 2,689 | 2,410 |
| `(?<!n)ess` | partial | — | 111 | 27 | error | error |

The Czech lexicon gives the same picture (RE2 24–48 ms, PCRE2 JIT 11–44 ms, the interpreter 37–248 ms).

**Patterns that backtrack badly** (nested repetition):

| Pattern | RE2 | PCRE2 | PCRE2 JIT |
| --- | ---: | ---: | ---: |
| `(a\|aa)+b` | 51 ms | 75 ms, 983 values hit the match limit | 26 ms, 983 at the limit |
| `(.*)*x` | 96 ms | **144 s**, 30 at the limit | **15 s**, 30 at the limit |
| `(\w+\W?)+@` | 73 ms | 5.8 s | 0.8 s |
| `(.+)+\d` | — | did not finish in 4 minutes | |

A value at the match limit is neither a hit nor a non-hit: PCRE2 returns an error, which pando would have to report or
treat as no match (a wrong answer).

## What else differs

- **The JIT needs an entitlement in a notarized app.** Under the hardened runtime (Korpora's release builds),
  `pcre2_jit_compile` fails ("no more memory") and PCRE2 silently runs interpreted: slower than RE2 on every pattern
  above. It works with `com.apple.security.cs.allow-jit` (tested: plain, hardened, hardened + allow-jit). Korpora doesn't
  have that entitlement; adding it allows writable-executable memory for the whole process (pando's JIT is in-process,
  as a dylib).
- **`\p{Han}` isn't the same set.** PCRE2 matches Script_Extensions, so CJK punctuation (。、「」〈〉·…) counts as Han
  (56,793 values instead of RE2's 56,604); RE2 uses the Script property. PCRE2's `\p{sc:Han}` is the strict one.
  `[form="\p{Han}+"]` would start finding 。。 if pando switched.
- **Worst case.** RE2 is linear in the input for every pattern; that is why pando's server can take any query. PCRE2
  backtracks: a query like `(.*)*x` takes seconds to minutes per attribute and needs the match limits set and their
  errors handled. Today's `std::regex` fallback has the same problem, so the fallback alone adds no new risk.
- **Build.** PCRE2 is BSD-3 (with an exception for binaries), builds static with CMake in seconds, and is packaged on
  Linux (`libpcre2-dev`, `pcre2-devel`) and Homebrew. Only PCRE2 would drop RE2 and abseil, a simpler build; RE2 +
  PCRE2 adds one library. In pando RE2 is used only in `src/core/regex_engine.{h,cpp}`, so either change is local.
- **Threads.** A compiled PCRE2 pattern is shared, but each match needs its own match data (per thread or per call),
  and JIT code a stack; RE2 needs neither.
- **Syntax.** PCRE2 takes all of RE2's syntax used here with the same results, plus backreferences, lookaround,
  possessive quantifiers and atomic groups.

## Conclusion

- **PCRE2 as the fallback (issue #2): yes.** It fixes the bug (498 hits instead of 84), is faster than the
  `std::regex` it replaces (6–33× with the JIT, 1–5× interpreted), supports lookbehind and `\p{…}` in those patterns,
  and changes nothing for the patterns RE2 takes. The backtracking risk is today's already.
- **PCRE2 as the only engine: not recommended.** The JIT is about twice as fast as RE2 on ordinary patterns, but only
  where JIT is allowed: in Korpora's notarized app it would need `allow-jit`, and without it every query gets 1.5–2.7×
  slower. Every query would also lose RE2's linear-time guarantee (seconds to minutes for nested repetitions, and
  match-limit errors), and `\p{Han}` and other script classes would change meaning.

## What Korpora does (decided 2026-12-09)

Upstream is Maarten's call; issue #2 stays as it is. Until it is fixed, Korpora builds pando with PCRE2 as the fallback,
without JIT (no `allow-jit` entitlement):
- `scripts/pando-patches/pcre2-fallback.patch` changes `src/core/regex_engine.{h,cpp}` (PCRE2 in UTF mode with
  `PCRE2_MATCH_INVALID_UTF`, one thread-local match block, a match-limit error counts as no match) and `CMakeLists.txt`
  (`find_package(PCRE2)`), and adds pando's own `regex_engine_test`. pando's 57 tests pass with it.
- `scripts/pando-patches.sh apply|revert` puts it in for the build and takes it out after, so the checkout stays as upstream
  has it. Used by `build-release-deps.sh` (which also fails if `libpando.dylib` has no PCRE2 in it) and `pando-spike.sh build`.
- `scripts/build-re2.sh` builds PCRE2 10.49 static, without JIT, next to RE2.
- Tests: `UnicodeRegexTests` gained two (backreferences and lookaround on characters; both fail on unpatched pando), so
  `make-release.sh` now expects 10; the VM smoke test checks `[form="(.)\1"]` on its Chinese sample.
- `scripts/pando-spike.sh status` says whether ufal/pando#2 is still open and whether the patch still applies to pando's
  newest commit. When the issue is closed, or the patch stops applying, check pando's fix and remove the patch (and PCRE2
  from `build-re2.sh`).

So the request in issue #2 stands as written: RE2 first, PCRE2 instead of `std::regex` for the rest. For Korpora, the
fallback works without `allow-jit` (interpreted, still faster than `std::regex`); with the entitlement those patterns
get the JIT.
