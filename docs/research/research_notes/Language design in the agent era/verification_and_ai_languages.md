# Formal verification and AI-era programming languages (research notes, 2026-12-20)

## Q1: Did Anthropic release a language "Ruffle or something" with formal validation?

### Takeaway
Yes. The user means **Rattle**, which Anthropic open-sourced as an unmaintained research preview on 2026-12-17 (three days before these notes). It is a Rust-like, dependently typed systems language. Contracts and proofs are checked down to x86 machine code. It is not a "simpler than Rust" language: it keeps Rust's syntax, borrow checker and lifetimes, and adds a dependent-type proof layer on top.

### Cited Findings
- Repo `anthropics/rattle` was created 2026-12-17, is licensed Apache-2.0, is written in Rust, and had 23,245 stars on 2026-12-20 (checked with `gh api repos/anthropics/rattle`) — [GitHub: anthropics/rattle](https://github.com/anthropics/rattle)
- The README states: "Research preview. Not maintained and not accepting contributions." It also warns that Rattle is not security audited — [Rattle README](https://github.com/anthropics/rattle)
- Self-description: "a Rust-like, dependently-typed language" with three goals: end-to-end correctness "down to their executable's bytes", 10x faster debug builds than Rust with under 100 ms edit-to-binary in incremental mode, and fast binaries from "a fully verified, self-hosted O3 backend that is competitive with LLVM O3" — [Rattle README](https://github.com/anthropics/rattle)
- Stated motivation: "We believe formal verification of programs is a critical technology for enabling the correct and secure development of software when LLMs write most code." The design is "intended to scale ... with increasing model intelligence, where smarter models can assist with mechanizing the proofs" — [Rattle README](https://github.com/anthropics/rattle)
- Three artifacts: the Rattle compiler and standard library; **AnTT**, a dependent type theory and proof assistant in which contracts and proofs are written (implements Cartesian cubical type theory); and a formal model of x86 processors and Linux processes in Lean and AnTT — [Rattle README](https://github.com/anthropics/rattle)
- Mechanism: functions carry `requires` / `ensures` contracts written in AnTT. Rattle has formal semantics on its MIR, contracts become proof obligations over MIR, and verified backends must prove semantics preservation. The surface-to-MIR frontend is trusted, because "the surface language does not currently have defined semantics" — [Rattle README](https://github.com/anthropics/rattle)
- Memory and type model: syntax, type system, MIR and standard library "all follow Rust's", and the borrow checker follows Polonius. Types are **linear by default**; `Drop` makes them affine; `Copy` makes them freely copyable. Rust-style lifetimes (`'a`, `for<'a>`, `T: 'static`) appear throughout the reference — [Rattle README](https://github.com/anthropics/rattle); [Rattle GUIDE.md](https://github.com/anthropics/rattle/blob/main/rattle/docs/GUIDE.md); [Rattle REFERENCE.md](https://github.com/anthropics/rattle/blob/main/rattle/docs/REFERENCE.md)
- No run-time overflow or bounds checks: `a + b`, `a[i]`, `n as u8`, float arithmetic (not-NaN) each create a proof obligation. Panics abort (no unwinding) — [Rattle GUIDE.md](https://github.com/anthropics/rattle/blob/main/rattle/docs/GUIDE.md)
- Proof workflow: for most safe code "the compiler handles the reasoning about memory and leaves you a list of goals". A proof is a value of a compiler-generated record type ("like filling in a struct"). A default tactic (`auto`) tries open goals. Raw-pointer code needs handwritten separation-logic proofs, "which is much more work" — [Rattle GUIDE.md](https://github.com/anthropics/rattle/blob/main/rattle/docs/GUIDE.md)
- The build is the verifier: the build fails unless every proof checks, except modules listed as unproved. `rattle build --unproved` and `proved = False` skip proofs, with "no guarantees for these builds, even for safe code" — [Rattle GUIDE.md](https://github.com/anthropics/rattle/blob/main/rattle/docs/GUIDE.md)
- It ships two Agent Skills (`rattle`, `antt`) for AI models. The `rattle` skill tells the agent to "expect twenty runs or more" per proof and never to pass by weakening a contract or adding `unproved`/`axioms` — [Rattle skills/rattle/SKILL.md](https://github.com/anthropics/rattle/tree/main/skills)
- Demos: a verified expression-language compiler to x86; a verified zlib that decompresses "about 1.5x as fast as libdeflate" (preliminary) with three implementations meeting one 500-line spec, inline AVX-512 assembly proved; a verified ray tracer; nearly all of Lean's Mathlib (over 230,000 theorems) translated to AnTT; Linux booting on the x86 model; Doom, GCC, Python, nginx running on the model — [Rattle README](https://github.com/anthropics/rattle)
- Open questions Anthropic lists itself include "Contract legibility: How can we make contracts legible to human readers that aren't familiar with AnTT?", incremental adoption within Rust crate graphs, FFI proofs, liveness/constant-time proofs, and package management (currently Bazel monorepo only) — [Rattle README](https://github.com/anthropics/rattle)
- Known limits: known holes in AnTT and Rattle; proofs end at an x86/Linux model whose match with real hardware "is tested, not proved"; most of the standard library has no functional contracts yet; the compiler cannot generate proofs for some safe code — [Rattle README](https://github.com/anthropics/rattle); [Rattle GUIDE.md](https://github.com/anthropics/rattle/blob/main/rattle/docs/GUIDE.md)
- Press coverage (secondary, consistent with the README): [The Decoder](https://the-decoder.com/anthropic-built-rattle-a-rust-inspired-language-that-formally-verifies-code-down-to-machine-level/), [Analytics India Magazine](https://analyticsindiamag.com/ai-news/anthropic-launches-rattle-a-new-programming-language-to-verify-ai-generated-code), [The New Stack](https://thenewstack.io/anthropic-rattle-verified-language/) (headline: "but there's a catch"; page blocked fetching, content not verified). One secondary source claims internal AI audits found dozens of frontend bugs — not verified against a primary source.
- Possible confusion candidate 2: **Rue**, by Steve Klabnik (Rust book author), implemented mostly by Claude. Goal: memory safety without GC, more ergonomic than Rust. It drops Rust's borrow checker and lifetime annotations, uses Swift-like `inout` parameters, forbids storing references in heap structures, has no borrowing iterators, and lists value, affine, linear and reference-counted ownership modes. Custom native backends, not LLVM. About 70,000 lines of compiler in two weeks. Klabnik: "there is going to inherently be some expressiveness loss" — [InfoQ, 2026-01-26](https://infoq.com/news/2026/01/steve-klabnik-rue-language-ai/); [The Register, 2026-01-03](https://www.theregister.com/2026/01/03/claude_copilot_rue_steve_klabnik/)
- Other name-alikes: Astral's `ruff` (Python linter) and `ty` are tools, not verification languages. Rocq is the renamed Coq. No other major-lab language release found besides Rattle; Mistral released **Leanstral** (a Lean 4 code agent, not a language) in March 2026 — [Lean FRO timeline](https://lean-lang.org/fro/about/)

### Inferences
- Rattle is the strongest signal so far that a frontier lab sees "LLM writes code plus machine-checked proof" as the target for systems code. But it is a research preview, unmaintained, and explicitly not production-ready.
- Rattle answers the user's question in the opposite direction from Matcha: it keeps Rust's full ownership/lifetime machinery and adds a much heavier annotation layer (dependent types, AnTT proofs). Its bet is that humans read contracts, not proofs, and machines write proofs. Anthropic itself names contract legibility as unsolved.
- Rue is the closer neighbor to Matcha's stated direction (no GC, no lifetime annotations, `inout`, restricted references). It shows the same idea was tried in 2026 by a credible designer, with the expressiveness cost stated openly.
- Rattle's "<100 ms edit-to-binary" goal shows fast feedback is a design priority even in a proof-heavy language aimed at agents.

### Gaps
- I did not find an anthropic.com blog post for Rattle. I read only the GitHub repo. Whether Claude wrote most of Rattle's code or proofs is not stated in the README.
- No independent benchmarks of Rattle's build-time or zlib claims yet (released three days ago).

## Q2: Verification-aware languages with LLMs: results, industry use, practicality

### Takeaway
LLM proof generation is strong for competition math in Lean and improving for code, but verified-code benchmarks show large gaps by language (Dafny far easier than Verus, Verus easier than Lean). The bottleneck has moved from proofs to specifications: many "verified" outputs prove weak or vacuous specs.

### Cited Findings
- Vericoding benchmark (Sept 2025, 12,504 tasks): best model union about 82% on Dafny, 44% on Verus, 27% on Lean. Claude Opus 4.1 led on Dafny, GPT-5 on Verus and Lean — [arXiv 2509.22908](https://arxiv.org/pdf/2509.22908) (numbers via search summary; also [OpenReview](https://openreview.net/forum?id=Zgh5kpGAm8&noteId=sdruIbAtDy))
- AlgoVeri (Feb 2026, 77 classical algorithms with aligned specs): with 15 repair rounds, 40.3% fully correct in Dafny, 24.7% in Verus, 7.8% in Lean. Authors attribute the gap to language design: Verus and Lean "trap models in persistent syntactic and semantic barriers" — [arXiv 2602.09464](https://arxiv.org/abs/2602.09464) (numbers via search summary, abstract not fetched)
- "Verified but Vacuous" (Nov 2026): a Dafny-as-IR pipeline with Claude Opus 4.7 reached 99.1% verifier acceptance on HumanEval, but only 1.9% of outputs bound the certificate to a spec-defined predicate. Even with spec binding enforced, 11.48% (MBPP-Rust) and 14.82% (VeriContest LC) still failed hidden tests. End-to-end rate on VeriContest LC: 7.79% for their pipeline, 5.51% GPT-5.5, 1.88% single-shot Opus 4.7 — [arXiv 2611.05590](https://arxiv.org/abs/2611.05590)
- Spec quality is a recognized problem: VerusEval (Oct 2026) and DafnyCert (Nov 2026) evaluate specification strength beyond verifier acceptance — [arXiv 2610.26464](https://arxiv.org/pdf/2610.26464); [arXiv 2611.15548](https://arxiv.org/pdf/2611.15548) (titles only)
- Harmonic's Aristotle: IMO 2025 gold-equivalent with Lean-verified solutions. On VERINA it proved 160 of 189 specs and disproved 23 with counterexamples. A leading model wrote sound and complete specs only about half the time on VERINA — [UVA course notes summarizing arXiv 2510.01346](https://www.cs.virginia.edu/~rmw7my/Courses/AgenticAISpring2026/Major%20Breakthroughs%20in%20Lean%204-Based%20Auto-Formalized%20Mathematics.html) (secondary)
- AlphaProof published in Nature, November 2025 — [Nature](https://www.nature.com/articles/s41586-025-09833-y); [Lean FRO timeline](https://lean-lang.org/fro/about/)
- Lean FRO timeline (Lean FRO's own page, so promotional) lists: Mistral Leanstral (Mar 2026); Amazon Automated Reasoning's largest-ever donation to Lean FRO (Jul 2026); Microsoft Research verifying production SymCrypt cryptography in Lean via Aeneas (Jul 2026); Anthropic Lean formalization of Fermat's Last Theorem (Sep 2026); AWS "Project C2 and Greenlight, both built on Lean" (Dec 2026); AWS SampCert verified differential-privacy primitives deployed in AWS Clean Rooms (PLDI 2025) — [Lean FRO about/timeline](https://lean-lang.org/fro/about/)
- Rattle ships a Lean proof of the Generalized Riemann Hypothesis "based on Levent Alpöge's proof with Claude", translated to 1.4 GB of AnTT terms, "not been peer-reviewed yet" — [Rattle README](https://github.com/anthropics/rattle)

### Inferences
- "LLM writes code plus proof" is practical today for small, well-specified functions in auto-active languages (Dafny-style, SMT-backed). It is not yet practical for general application code: end-to-end correct rates on contest-style tasks are single digits to ~40%.
- The language design of the verifier strongly affects LLM success. Simpler, more automated verification (Dafny) beats more expressive or more manual systems (Verus, Lean). This is a relevant data point for Matcha: "easy for agents" correlates with high automation and few annotation forms.
- Industry use concentrates in high-value kernels (crypto, authorization, privacy primitives), not general business code.

### Gaps
- I did not verify AlgoVeri and vericoding numbers against full PDFs. DafnyBench, Clover, miniCodeProps, VerusBench/AutoVerus 2026 numbers not collected (tool budget).
- No primary AWS source for Project C2 / Greenlight.

## Q3: Arguments that AI makes formal verification mainstream, and counter-arguments

### Takeaway
The main pro argument (Kleppmann, Dec 2025) is economic: LLMs make proofs cheap, and AI code needs checks humans cannot do by review. The main counter-arguments: specs are the hard part, verified outputs are often vacuous, and most daily bugs come from unclear requirements, not provable properties.

### Cited Findings
- Kleppmann's three reasons: verification gets vastly cheaper with LLMs; AI-generated code needs verification so humans can skip review; a proof checker's precision offsets LLM unreliability because invalid proofs are rejected. He expects culture, not technology, to become the limit — [Kleppmann, 2025-12-08](https://martin.kleppmann.com/2025/12/08/ai-formal-verification.html)
- Cost baseline he cites: seL4 has about 8,700 lines of C and about 200,000 lines of Isabelle proof, about 20 person-years (about 23 proof lines per code line) — [Kleppmann](https://martin.kleppmann.com/2025/12/08/ai-formal-verification.html)
- He concedes the challenge shifts to specifications, but says "writing the spec is vastly easier and quicker than writing the proof by hand" — [Kleppmann](https://martin.kleppmann.com/2025/12/08/ai-formal-verification.html)
- Simon Willison noted the post focuses on Dafny, Nagini and Verus and cites a March 2025 JetBrains Research paper with promising Claude 3.5 Sonnet results — [Simon Willison](https://simonwillison.net/2025/Dec/9/formal-verification/)
- HN counter-arguments: formal verification does not address most daily problems (unclear requirements, vendor-forced updates); a limited form of formal verification is already mainstream as type systems — [Hacker News thread](https://news.ycombinator.com/item?id=46294574)
- Empirical counter-evidence: high verifier acceptance can hide vacuous specs (99.1% accepted vs 1.9% spec-bound) — [arXiv 2611.05590](https://arxiv.org/abs/2611.05590)
- Anthropic's own Rattle README lists contract legibility for humans as open, and says verification "clearly states its assumptions" but cannot cover FFI, liveness, or timing — [Rattle README](https://github.com/anthropics/rattle)

### Inferences
- Both sides agree human attention moves from code to specs. If code is machine-checked, the human-readable surface that matters is the contract, not the body. This weakens "the code must be easy to read" as the only argument, but strengthens "the spec/contract notation must be easy to read".
- Type systems and ownership checks (what Matcha does) are the already-mainstream, fully automatic end of the same spectrum.

### Gaps
- No large-scale industry survey on formal-methods adoption due to AI found.

## Q4: New languages explicitly designed for LLMs or agents

### Takeaway
"AI-native" languages exist but are early and mostly marketed through blogs. Their common design choices are fast local feedback, sandboxed execution, integrated tests, and AI-aware tooling, rather than radically new semantics.

### Cited Findings
- MoonBit (IDEA, Shenzhen): describes itself as a language and end-to-end toolchain "built with AI in mind", with tests, proofs, structured concurrency and a sandbox; Wasm is the main agent execution target — [MoonBit blog](https://www.moonbitlang.com/blog/building-agents-moonbit)
- MoonBit 1.0 reportedly announced 2026-11-26; single-outlet claim of about 36,000 packages — [Pandaily](https://pandaily.com/idea-moonbit-1-0-programming-language-ai-agents) (unverified)
- A Sept 2026 landscape survey lists MoonBit's AI sampler that checks syntax locally and semantics globally with backtracking, plus a coding agent "MoonBit Pilot"; BAML markets itself as "the programming language for agents" — [cognitive-fab/poly landscape-2026-09](https://github.com/cognitive-fab/poly/blob/main/docs/research/landscape-2026-09.md) (secondary)
- Other named contenders: Zero, NanoLang, Mojo — [DEV Community comparison](https://dev.to/elbayoumi/five-languages-for-agent-written-code-compared-honestly-22b5) (blog, low authority); a directory exists at [agentlanguages.dev](https://agentlanguages.dev/languages/moonbit/)
- Agent-orchestration languages (a different category): Pel — [arXiv 2505.13453](https://arxiv.org/pdf/2505.13453); "Agent-Native by Design" — [arXiv 2611.21298](https://arxiv.org/pdf/2611.21298)
- Rattle (Q1) is the most serious "for AI-written code" language: fast incremental builds, build-as-verifier, agent skills shipped in-repo, goal output designed for copy-paste by agents ("Never guess a name: copy it") — [Rattle skill](https://github.com/anthropics/rattle/tree/main/skills)

### Inferences
- Recurring design choices: (1) fast edit-check loop (Rattle <100 ms, Rue custom backend, MoonBit fast compile); (2) machine-readable, actionable errors/goals; (3) shipped agent instructions (skills); (4) sandboxed execution. None of these require the language to be hard for humans.
- No evidence yet that any AI-native language has wide adoption. LLMs still do best in languages with large training corpora (inference, no direct 2026 study collected).

### Gaps
- I did not collect primary MoonBit docs on structured errors or adoption figures. "Zero" and "NanoLang" not verified.

## Q5: Spec-driven development and property-based testing as lighter alternatives

### Takeaway
Property-based testing (PBT) with agents is a working, cheaper alternative to proofs: agents infer properties and find real bugs in popular libraries. It catches bugs but does not prove absence.

### Cited Findings
- "Agentic Property-Based Testing" (Maaz, DeVoe, Hatfield-Dodds, Carlini; Oct 2025, NeurIPS 2025): a Claude Opus 4.1 agent infers properties, writes Hypothesis tests, runs them and judges failures. Across 100 popular Python packages, 56% of bug reports were valid; 86% of the 21 top-ranked bugs were valid. 5 bugs reported, 3 patches merged (including NumPy) — [arXiv 2510.09907](https://arxiv.org/abs/2510.09907v1)
- PBT-Bench (May 2026): 100 PBT problems across 40 Python libraries; Hypothesis scaffolding lifts mid-capability models by over 20 points, less for the strongest models — [arXiv 2605.15229](https://arxiv.org/abs/2605.15229)
- Aristotle disproved 23 VERINA specs by counterexample, showing proof tools double as spec-bug finders — [UVA notes](https://www.cs.virginia.edu/~rmw7my/Courses/AgenticAISpring2026/Major%20Breakthroughs%20in%20Lean%204-Based%20Auto-Formalized%20Mathematics.html)

### Inferences
- A spectrum exists: types/ownership (automatic, always on) → contracts plus PBT (cheap, probabilistic) → contracts plus proofs (Dafny/Verus/Rattle, expensive). For a language like Matcha, built-in contracts that can be both tested (PBT) and later proved may be a low-cost hedge.

### Gaps
- Did not research AWS Kiro or other "spec-driven development" products in detail.
