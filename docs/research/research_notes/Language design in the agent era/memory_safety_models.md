# Memory-safety and borrowing models in systems languages (status late 2026) vs. Matcha's path-based references

Research date: 2026-12-20. Matcha's design for reference: a reference carries an arrow to the places it may point at, e.g. `item first(items: []Point): *Point -> items[_]` or a parameter `selection: &Selection { target -> point.* }`. "Many readers or one writer" is checked per path. No GC, no lifetime variables.

## Rust: Polonius, place-based lifetimes, view types, internal references

### Takeaway
Rust's own roadmap now contains Matcha's core idea. Niko Matsakis proposed "places as lifetimes" (`'x.y`, `'(x.y, z)`) in June 2024, and it sits on the official 2026 "Borrow Checker Within" roadmap. But it is labeled "Future" and needs bikeshedding. Only Polonius Alpha (a flow-sensitive checker, not a syntax change) is close to shipping.

### Cited Findings
- Polonius Alpha was turned on in nightly on 2026-08-04. The team said there are "no known remaining issues" with the subset they plan to stabilize, and aimed to "stabilize prior to the end of the year." — [Rust blog, 2026-08-04](https://blog.rust-lang.org/2026/08/04/enabling-polonius-alpha-on-nightly)
- Polonius Alpha is "flow-sensitive". It accepts the conditional-return case (`get_mut_or_default`, NLL problem case #3) and a reborrow example that NLL rejects. — [Rust blog, 2026-08-04](https://blog.rust-lang.org/2026/08/04/enabling-polonius-alpha-on-nightly)
- Polonius Alpha is not a superset of legacy Polonius. A linked-list loop (`while let Some(now) = p { p = &mut now.next }`) still fails. The team has "no concrete plans" for further Polonius feature work after stabilization. — [Rust blog, 2026-08-04](https://blog.rust-lang.org/2026/08/04/enabling-polonius-alpha-on-nightly)
- Performance: Alpha does "strictly equal or more work compared to NLL". Worst observed regression is 2–3x on borrow-heavy crates. — [Rust blog, 2026-08-04](https://blog.rust-lang.org/2026/08/04/enabling-polonius-alpha-on-nightly)
- I found no source that confirms Polonius Alpha shipped in a stable release by 2026-12-20. InfoWorld reported that stabilization was expected "later in the year". — [InfoWorld](https://infoworld.com/article/4206875/rust-preps-improved-borrow-checker-for-stabilization.html)
- The 2026 roadmap "The Borrow Checker Within" (contact: Niko Matsakis) has three features on top of Polonius. Place-based lifetimes: status "Future", "has an existing formulation that needs bikeshedding", examples `'map`, `'self.text`. View types: "Experiment planned for 2026", "open design questions around strong updates", funding still an "Ask". Internal (self-referential) references: "Future", formalized only "for a simplified Rust variant", example `&'self.text str`. — [Rust project goals 2026 roadmap](https://goals.rust-lang.org/2026/roadmap-borrow-checker-within.html)
- Original proposal (2024-06-02): places as lifetimes with syntax `'x` (borrowed from `x`), `'x.y` (borrowed from field `y`), `'(x.y, z)` (borrowed from either). Examples: `&'self.model str`, `&'map mut V`. Motivation: lifetimes are a concept users "rarely think about explicitly", and place names would make many lifetime parameters unnecessary. — [Matsakis, "The borrow checker within" (2024)](https://smallcultfollowing.com/babysteps/blog/2024/06/02/the-borrow-checker-within/)
- View types in the same post: `fn increment_counter(&mut {counter} self)`. Stated limits: field names appear in the signature, so view types are "not well suited to public interfaces"; listing field sets repeatedly is tedious; named field groups could help later; strong updates are open. — [Matsakis (2024)](https://smallcultfollowing.com/babysteps/blog/2024/06/02/the-borrow-checker-within/)
- Internal references in the same post: `headers: Vec<(&'self.text str, &'self.text str)>`. It assumes a "true deref" trait, where a deref result stays valid when the owner moves (true for `String`/`Vec` heap data, not for inline data). — [Matsakis (2024)](https://smallcultfollowing.com/babysteps/blog/2024/06/02/the-borrow-checker-within/)
- Chris Fallin's "path generics" sketch (2024-06-12) extends this: `struct S<path &Data> { part1: &'Data [u8] }`, branded handles `Handle<self>` that hold no borrow, and methods that borrow the parent only during a call. — [Fallin, "Rust path generics" (2024)](https://cfallin.org/blog/2024/06/12/rust-path-generics/)
- Fallin lists open problems: paths cannot express a union ("meet") of two paths in his sketch, so "paths don't fully replace lifetimes"; well-formedness and subtyping of path parameters are unsolved; invalidation guarantees rely on a "handwavy" virtual-field idiom; graph handles need generativity per dynamic instance, not per program point. — [Fallin (2024)](https://cfallin.org/blog/2024/06/12/rust-path-generics/)
- Academic model: "Place Capability Graphs" (Grannan, Summers, Müller et al., arXiv 2503.21691, v5 Aug 2025) models Rust ownership and borrowing in terms of places, including composite types that store borrows, function signatures and loops. — [arXiv 2503.21691](https://arxiv.org/abs/2503.21691)

### Inferences
- Matcha's `*Point -> items[_]` is close to Matsakis's `&'items Point`, and `target -> point.*` is close to `'point` (whole place). Matcha's sub-element precision (`items[_]` vs `items`) has no direct counterpart in Matsakis's syntax. It does have one in Mojo 1.0 interior origins and in Nick Smith's `people*.name` (see Mojo section).
- Main difference: Rust keeps lifetime variables and adds place names as a shorthand. Matcha proposes place names as the only mechanism. The open Rust problems (unions, generics over paths, public-API privacy, strong updates) are the ones Matcha must also solve. Rust has not solved them in two-plus years.
- Polonius is about *checker precision* (which programs pass), not *annotation syntax*. Matcha's readability claim is about syntax. These are separate axes.

### Gaps
- I did not find a 2025–2026 Matsakis blog post that updates the place-based syntax. The roadmap page is the latest status. I could not confirm the `'{x.y}` spelling from the task prompt. The 2024 post uses `'x.y` and `'(x.y, z)`.
- I did not read the Place Capability Graphs full paper. Its relevance to signature syntax is unverified.

## Mojo: origins (formerly lifetimes) and interior origins

### Takeaway
Mojo already lets a signature name a *place* as the target of a returned reference: `-> ref[self.names[0]] String`, and unions `-> ref[a, b] String`. Mojo 1.0 (2026-08-11) added experimental "interior origins": references into a `List` element are bound to the list's interior, so `append()` invalidates them. This is the closest shipped analog of Matcha's `items[_]`. But generic structs that store references still need an origin *parameter*, which is a lifetime variable in all but name.

### Cited Findings
- An origin is "a compile-time value that tracks which variable owns a value and whether a reference can mutate it". It is tracked symbolically by name, not by address. — [Mojo manual: lifetimes, origins, references](https://mojolang.org/docs/manual/values/lifetimes.md)
- Syntax: `ref[origin] arg: Type`; `ref[self]` is shorthand for `ref[origin_of(self)]`; `origin_of(x.y)` derives an origin from a path; returned refs require an origin, e.g. `-> ref[self.names[0]] String`. — [Mojo manual](https://mojolang.org/docs/manual/values/lifetimes.md)
- Unions: `def pick_one(cond: Bool, ref a: String, ref b: String) -> ref[a, b] String`. A union is mutable only if all parts are mutable. Widening is implicit, narrowing is never implicit. — [Mojo manual](https://mojolang.org/docs/manual/values/lifetimes.md)
- Origin kinds: `ImmOrigin`, `MutOrigin`, `Origin[mut=...]`, `ImmStaticOrigin`, untracked origins, and wildcard `UnsafeAnyOrigin` which disables "ASAP destruction and argument exclusivity checks". — [Mojo manual](https://mojolang.org/docs/manual/values/lifetimes.md)
- Origins are used to check that references do not outlive values, to "enforce mutable exclusivity between references", and for ASAP destruction. — [Mojo std origin docs](https://mojolang.org/docs/std/origin/)
- Mojo 1.0.0 released 2026-08-11. "Interior origins" are an experimental feature. `List` element references are bound to an interior origin. Example: `ref elem = list[0]; list.append(4); print(elem)` gives "error: use of invalidated interior reference". Adopted by `List`, `Deque`, `Variant`, `String`, `Dict`, `LinkedList`, `OwnedPointer`, `HostBuffer`. — [Mojo 1.0.0 release notes](https://mojolang.static.modular.com/releases/v1.0.0/)
- Mojo 1.0 structs that hold pointers take an origin parameter: `struct Example[origin: Origin]: var ptr: Pointer[Int, Self.origin]`. Hiding `UnsafeAnyOrigin` in a field is now an error. Exclusivity checking now also catches `unsafe_memcpy` within one buffer. — [Mojo 1.0.0 release notes](https://mojolang.static.modular.com/releases/v1.0.0/)
- Nick Smith's design sketch "An alternative model for 'lifetimes' in Mojo" (comments from Nov 2024): a "lifetime" should model "the set of variables that a pointer can target". Regions are compile-time sets of variables. Syntax example: `List[Pointer[{people*.name, animals*.name, default_name}]]`. Mutation is an effect: `fn swap[T: Movable, r: Region[T]](ref[r] x: T, ref[r] y: T) mut r`. Unique references are not modeled. The author notes Mojo 1.0 adopted a variation called "Interior Origins". — [nmsmith gist](https://gist.github.com/nmsmith/cdaa94aa74e8e0611221e65db8e41f7b)
- In that gist's comments, readers raised missing formal semantics and disjointness concerns. The author considers inability to express first-class pointers into arrays (in a related paper) a "serious limitation". — [nmsmith gist](https://gist.github.com/nmsmith/cdaa94aa74e8e0611221e65db8e41f7b)

### Inferences
- Nick Smith's `{people*.name, default_name}` is almost the same idea as Matcha's `-> items[_]` / `point.*`: a set of paths with a wildcard for elements. This is the strongest prior art found. Matcha is not novel in the core idea.
- Mojo shows the limit of "no lifetime variables": when a *generic* function or a *struct* stores or forwards references, you need a parameter that stands for "some set of places" (`r: Region[T]`, `struct Example[origin: Origin]`). Matcha needs an answer for this case, or it must forbid storing references in user structs (Hylo's choice) or restrict it to concrete paths.
- Matcha's arrow (`-> items[_]`) reads after the type. Mojo puts the place inside the type (`ref[items] T`). The readability difference is syntax placement, not semantics.

### Gaps
- I found no source on whether `origin_of(self.x)` is field-sensitive for exclusivity (distinct from `self.y`), or collapses to the root variable. This matters for comparing with Matcha's per-path checking.
- No user-experience data on whether Mojo developers find origins easier than Rust lifetimes.

## Swift: ~Copyable, ~Escapable, @lifetime, Span

### Takeaway
Swift names dependency *sources* (parameters), not sub-paths: `@lifetime(borrow self)`, `@lifetime(copy value)`. Nonescapable types (SE-0446) are accepted. `@lifetime` is still experimental (`@_lifetime`) and in its third pitch as of Feb 2026.

### Cited Findings
- SE-0446 Nonescapable Types was "accepted with modifications". It adds `~Escapable`. A follow-up proposal would add lifetime dependencies for values that are not strictly passed downward. — [Swift forums: SE-0446 acceptance](https://forums.swift.org/t/accepted-with-modifications-se-0446-nonescapable-types/75504)
- Lifetime dependencies were introduced as an experimental feature for Swift 6.2 to build safe APIs such as `Span` and `MutableSpan`. — [Swift forums: experimental lifetime dependencies in 6.2](https://forums.swift.org/t/experimental-support-for-lifetime-dependencies-in-swift-6-2-and-beyond/78638)
- Pitch #3 (2026-02-25) proposes a `@lifetime` attribute. Experimental spelling `@_lifetime` behind the `Lifetimes` feature flag. Forms: `@_lifetime(borrow self)`, `@lifetime(copy value)`, `@lifetime(immortal)`. Example: `Array.span` uses `@_lifetime(borrow self)`. The pitch does not cover dependencies on sub-paths or properties. One commenter calls `@lifetime(target: ...)` forms less ergonomic and suggests putting annotations on return types. — [Swift forums: Pitch #3](https://forums.swift.org/t/pitch-3-compile-time-lifetime-dependency-annotations/84968)
- A newer pitch would allow nonescapable elements in `Span` and `Ref`, with element lifetime copied from the container. — [Swift forums pitch](https://forums.swift.org/t/pitch-allow-nonescapable-elements-in-span-and-ref/86835)

### Inferences
- Swift is the closest to Matcha in *intent* (no lifetime variables, annotations name a parameter) but coarser: it names whole parameters, not `items[_]` or `point.*`. Swift relies on exclusivity enforcement (static plus dynamic) for "one writer", not per-path signature annotations.
- Swift's slow path (2024 pitch, 2026 still experimental) shows that adding reference-returning APIs to a value-semantics language takes years even for Apple.

### Gaps
- I did not confirm whether `@lifetime` was accepted or shipped in Swift 6.3 / later in 2026.

## Hylo (formerly Val): mutable value semantics

### Takeaway
Hylo avoids the problem: references are second-class. Subscripts *project* a value for a short time instead of returning a storable reference. This removes lifetime annotations but also removes stored references. I found no 2025–2026 status report.

### Cited Findings
- Hylo is built on mutable value semantics to make ordinary code memory safe, type safe and data-race-free. — [Hylo homepage source](https://github.com/hylo-lang/hylo-lang.github.io/blob/main/index.md)
- Subscripts "temporarily yield" a value to the caller instead of returning it. One subscript can bundle `let`, `inout`, `set` variants. — [Hylo language tour: subscripts](https://docs.hylo-lang.org/language-tour/subscripts)
- `inout` bindings project a value or part of one mutably, and a mutable value is reachable through exactly one binding at a time. — [Hylo language tour: bindings](https://docs.hylo-lang.org/language-tour/bindings)
- A Hylo designer argued on the Swift forums that binding a subscript's result directly lets the result depend on argument lifetimes without a lifetime annotation. — [Swift forums post](https://forums.swift.org/t/pitch-non-escapable-types-and-lifetime-dependency/69865/111)

### Inferences
- Matcha sits between Hylo and Rust: it allows stored/returned references (unlike Hylo) but names them by place (unlike Rust's variables). Matcha's `first(items) -> items[_]` is a Hylo subscript that the caller may keep in a local.
- Hylo's lesson: the simplest model drops stored references. Every step toward storing references (structs with reference fields, iterators, graphs) brings back some form of region parameter.

### Gaps
- No reliable 2025–2026 release or activity report for Hylo found. A personal notes page claims no major language adopted projections by May 2026. I could not verify it.

## Scala 3 capture checking: sets of names as the annotation

### Takeaway
Scala 3 capture checking annotates types with *sets of named capabilities* (variables), and "reach capabilities" (`x*`) name what a container holds. This is a second, independent prior-art line for "name the places, not a lifetime variable". Separation checking (aliasing control) is still experimental.

### Cited Findings
- Capture sets record in a type which capabilities values of that type can access. Smaller sets give smaller types (subtyping). Capture checking is "quite mature" and expected to stabilize. Separation checking is "a bit more fluid". — [Scala docs: tracked capabilities](https://scala-lang.org/api/3.x/docs/experimental/capture-checking/overview.html)
- Reach capabilities (System Capless, Xu et al., OOPSLA 2025) name what a box contains. The authors migrated the Scala collections library and an async library and report "minimal changes". — [arXiv 2509.07609](https://www.arxiv.org/abs/2509.07609)
- System Capybara (2026) extends the capture checker with a separation checker for separation and freshness. — [arXiv 2607.09383](https://arxiv.org/pdf/2607.09383)

### Inferences
- Scala's `x*` reach capability is structurally similar to Matcha's `point.*` and `items[_]`. The theory for "path with wildcard into contents" exists in published form.
- Scala needed a separate checker (separation checking) for "one writer". Name-sets for *where* and exclusivity for *who mutates* are two problems even when they share syntax.

### Gaps
- Scala is GC-based. Its results apply to the annotation theory, not to deallocation safety.

## Other languages: Vale, Austral, Inko, Carbon, Zig, Fil-C, Ante, Lobster

### Takeaway
No other active language uses path-based reference annotations. The field splits into: runtime checks (Vale generational references, Fil-C GC + capabilities, Zig optional spatial checks), and type-level approaches still in design (Carbon, which now points at Ante). Carbon is the most relevant: its updated strategy (P5914) builds on Ante's "safe, shared mutability".

### Cited Findings
- Vale: region borrow checker and hybrid-generational memory are listed as upcoming, not available. — [Vale: memory safe](https://vale.dev/memory-safe); a personal wiki says development paused as of May 2026 (unverified) — [tamnd notes](https://tamnd.github.io/brain/research/memory-management/ownership/02_vale_generational_references/)
- Fil-C: memory-safe C/C++ via concurrent GC and "invisible capabilities", claims "zero escape hatches". LWN (Oct 2025) reports it can compile most of a Linux user space and has one active contributor. — [fil-c.org](https://fil-c.org/); [LWN, 2025](https://lwn.net/Articles/1042938/)
- Zig: runtime spatial checks in Debug/ReleaseSafe, removed in ReleaseFast. No temporal safety (use-after-free). — [Zig overview](https://ziglang.org/learn/overview/); [Scattered Thoughts: How safe is Zig](https://www.scattered-thoughts.net/writing/how-safe-is-zig/)
- Carbon: 2025 roadmap goal was a concrete memory-safety design; 0.1 milestone "at the soonest, the end of 2026". Temporal safety via the type system, without GC or refcounting, following Rust's direction. — [Carbon P4880](https://docs.carbon-lang.dev/proposals/p4880.html); [Carbon roadmap](https://docs.carbon-lang.dev/docs/project/roadmap.html)
- Carbon P5914 "Updating Carbon's safety strategy" builds temporal and data-race safety "on the concepts of safe, shared mutability in the Ante Language". — [Carbon P5914](https://docs.carbon-lang.dev/proposals/p5914.html)
- Carbon's safety design page says the soundness model for safe Carbon is future work. — [Carbon safety design](https://docs.carbon-lang.dev/docs/design/safety/)

### Inferences
- Ante's "shared mutability" being adopted by Carbon signals that the industry looks for alternatives to strict "aliasing xor mutation". Matcha's strict "many readers or one writer" per path is the Rust rule at finer granularity, not a relaxation.

### Gaps
- Austral (linear types), Inko (single ownership + runtime borrow counts), Ante, Lobster (compile-time refcount elision): I did not fetch 2025–2026 sources in this pass. Do not cite status for them from these notes.

## C++: Safe C++ vs. profiles

### Takeaway
The C++ committee chose profiles over a Rust-style borrow checker (Safe C++) in 2025. Whether profiles made C++26 is disputed in the sources found.

### Cited Findings
- The Safety and Security group voted to prioritize Profiles over Safe C++. Sean Baxter: "Safe C++ is not being continued." Vote: 20/45 encouraged Safe C++, 30/45 encouraged profiles. — [The Register, 2025-09-16](https://www.theregister.com/2025/09/16/safe_c_proposal_ditched/)
- Stroustrup said the committee "did not guarantee" profiles would be in C++26. A critic said profiles failed to get into C++26. Baxter argued profiles "will not ever work". — [The Register, 2025-09-16](https://www.theregister.com/2025/09/16/safe_c_proposal_ditched/)
- Techzine reported the proposal was not formally rejected. — [Techzine](https://www.techzine.eu/news/devops/134679/c-opts-for-profiles-and-leaves-safe-c-behind/)

### Inferences
- Bolting Rust-style lifetimes onto an existing language met strong resistance. This supports designing the model into a new language from the start, but it also shows that lifetime annotation burden is a real adoption barrier.

### Gaps
- No confirmed 2026 source on what the final C++26 text includes.

## Known problems of place/path-based approaches

### Takeaway
The prior art agrees on five hard spots: (1) generics and stored references need an abstract "set of places" parameter; (2) field names in public signatures break encapsulation; (3) unions and subtyping of path sets; (4) self-referential types need a "true deref"/stable-address guarantee; (5) graphs and handles need per-instance branding. None is solved in a shipped language.

### Cited Findings
- Public APIs: view types expose field names, so they are "not well suited to public interfaces". Named field groups are a proposed fix. — [Matsakis (2024)](https://smallcultfollowing.com/babysteps/blog/2024/06/02/the-borrow-checker-within/)
- Strong updates (changing initialization state through a view) are an open design question in 2026. — [Rust 2026 roadmap](https://goals.rust-lang.org/2026/roadmap-borrow-checker-within.html)
- Unions: Fallin's path sketch cannot express "from either path", so paths do not fully replace lifetimes. Mojo (`ref[a, b]`) and Matsakis (`'(x.y, z)`) solve it with sets. — [Fallin (2024)](https://cfallin.org/blog/2024/06/12/rust-path-generics/); [Mojo manual](https://mojolang.org/docs/manual/values/lifetimes.md)
- Generics: Nick Smith's model still needs `r: Region[T]` parameters for generic functions such as `swap`, and associated regions for traits like `Iterator`. — [nmsmith gist](https://gist.github.com/nmsmith/cdaa94aa74e8e0611221e65db8e41f7b)
- Stored references: Mojo 1.0 requires an origin parameter on structs with pointer fields. — [Mojo 1.0.0 release notes](https://mojolang.static.modular.com/releases/v1.0.0/)
- Self-referential types: formalized only for a simplified Rust and depend on a "true deref" trait. — [Matsakis (2024)](https://smallcultfollowing.com/babysteps/blog/2024/06/02/the-borrow-checker-within/); [Rust 2026 roadmap](https://goals.rust-lang.org/2026/roadmap-borrow-checker-within.html)
- Graphs/handles: branding needs generativity per dynamic instance, or objects allocated in a loop get indistinguishable handle types. — [Fallin (2024)](https://cfallin.org/blog/2024/06/12/rust-path-generics/)
- Specialization: making lifetimes/origins part of types at monomorphization conflicts with Rust's property that borrow checking is "semantically inert" (kornel's reply). — [Rust internals thread, 2025-07](https://internals.rust-lang.org/t/borrow-checking-without-lifetimes-and-specialization-soundness/23207)
- Mojo wildcard origins (`UnsafeAnyOrigin`) turn off exclusivity checks, and Mojo 1.0 made the escape hatch explicit (`as_unsafe_any_origin()`). — [Mojo 1.0.0 release notes](https://mojolang.static.modular.com/releases/v1.0.0/)

### Inferences
- Verdict on novelty: the *core idea* (references name the places they point into, with sets and element wildcards) is not new. Matsakis (2024), Fallin (2024), Nick Smith (2024), Mojo origins and Mojo 1.0 interior origins (2026), and Scala reach capabilities (2025) all have it. What could still be distinctive in Matcha: making paths the *only* mechanism, a consistent arrow syntax after the type, and per-path exclusivity as the default reading. Matcha's value claim must rest on readability and simplicity, not novelty.
- The idea is viable for local and function-signature cases. All sources hit the same wall at generic containers, structs that store references, and public APIs. That is where Matcha's design is most at risk and where it should prototype first.
- Readability claim: place names are more concrete than `'a`, and Matsakis argues the same. But no source provides user studies. The claim is plausible, not demonstrated.

### Gaps
- No empirical study (user study, LLM-generation study) compares readability of place-based vs. lifetime-variable annotations.
- No found source on how path-based systems handle trait objects or opaque return types (`impl Trait`) whose internal paths are hidden.

## Government and industry memory-safety pressure

### Takeaway
US guidance set 2026-01-01 as the date for memory-safety roadmaps for existing C/C++ products. It is guidance, not law. Pressure supports "memory safe without GC" as a market position, but "memory safe" in this guidance also includes GC languages.

### Cited Findings
- CISA/FBI Product Security Bad Practices: by 2026-01-01, manufacturers of existing products in memory-unsafe languages should publish a memory-safety roadmap. New products should use memory-safe languages. These are recommendations, not mandatory rules. — [TechRepublic](https://techrepublic.com/article/cisa-fbi-memory-safety-recommendations); [The New Stack](https://thenewstack.io/feds-critical-software-must-drop-c-c-by-2026-or-face-risk/)
- "The Case for Memory Safe Roadmaps" (CISA, NSA, FBI and international partners, Dec 2023) is the base guidance. — [CISA](https://www.cisa.gov/case-memory-safe-roadmaps)
- CISA published further guidance on reducing memory-related vulnerabilities on 2025-06-24. — [CISA alert 2025-06-24](https://www.cisa.gov/news-events/alerts/2025/06/24/new-guidance-released-reducing-memory-related-vulnerabilities)

### Inferences
- The pressure targets C/C++ incumbents. A new language gains nothing regulatory from "no GC". Its argument is performance and predictability.

### Gaps
- No official source found on compliance with the 2026-01-01 date.
- EU Cyber Resilience Act: not researched in this pass. I have no sourced claim about whether it mentions memory safety.
