# Core model of the reference checker

A shorter model with a simpler idea for locks is in [path-model.md](path-model.md). The checker follows that one. This document stays as history.

Status — revised draft for review. The safety argument in §5 is conditional. The TypeScript checker has separate obligations (§8).

## 0. Purpose

This model specifies what a checker must establish before accepting a typed Matcha program. The central distinction is between **where a reference might point** and **whose authority an access definitely has**. At a control-flow merge, a possible conflict on either path matters. Permission to ignore that conflict needs evidence on every path where it could arise.

- Sections 1–4 define places, the abstract state, six MIR operations and liveness.
- §5 states the safety claim, its assumptions and the preservation argument.
- Sections 6–7 give the lowering and cross-reference the surface rules. The draft keeps explicit resource consumption, last-use checking and signature-only calls.
- Sections 8–9 record differences from the prototype and remaining work.

An analysis may retain alternatives separately or approximate them conservatively. If it cannot establish a precondition, it must refine the state or reject the operation. Missing information must never grant an access. This can reject programs the prototype accepts.

### Notation

| Symbol | Meaning |
|---|---|
| `p`, `q`, `c` | places (section 1) |
| `h` | a holder: a place that holds a reference (1.6) |
| `p ⊑ q` | `p` is named within `q`: a syntactic prefix relation on paths |
| `p ⊑ᵢ q` | `p` is inside `q`: reachable by zero or more owned projections including summary reentry (§1.4) |
| `p ⋈ q` | `p` and `q` overlap (1.5) |
| `own(p)` | the owned memory of `p`: every `q` with `q ⊑ᵢ p` |
| `γ(p)` | the concrete memory locations that `p` names at run time (1.4) |
| `Pt(h)` | the targets of `h` (2) |
| `Ln(h)` | the loans of `h`: pairs `(k, q)` with kind `k` and place `q` (2) |
| `Par(h)` | possible keep dependencies on reference values used to obtain `h` (§2.2) |
| `Mv`, `Own` | the names that may be moved, and the names that may still own a value (2) |
| `InUse(n)` | the holders in use at a point inside MIR node `n` (4) |
| `Auth(v,h)` | on all represented paths, the loan used by `v` is the same as or descends from the loan of `h` (§2.3) |

## 1. Places and the memory graph

### 1.1 Roots

A place starts at a root. There are four kinds of roots:

1. A local of the unit: a `val`, a `var`, a parameter, a loop binding or a `match` binding.
2. A MIR temporary. It holds a value under construction or a call argument until its single use.
3. A hidden local: the slice of a `for` loop, or the list of a `drain` loop.
4. An external root names storage supplied by the caller. Write `entry(p.*)` for the target on entry. Reassigning `p` changes future resolutions of `p.*` and leaves the entry root unchanged. Different external roots can alias.

### 1.2 Steps

A path is a root followed by steps. Each step is inline or an indirection.

| Step | Written in paths | Kind | Meaning |
|---|---|---|---|
| field | `.f` | inline | a field of a structure |
| case | `.C` | inline | the payload of union case `C` |
| box | `.box` | inline | the value that a box owns |
| elements | `._` | inline, summary | all elements of a list |
| create cell | `.#s` | inline, summary | all cells that `create` site `s` makes |
| call cell | `.#cN` | inline, summary | all cells that call site `N` gets under a `new` arrow |
| allocation state | `.#alloc` | inline | the bookkeeping of an arena that `create` reads |
| follow | `.*` | indirection | the target of a reference or a slice |
| chain summary | `.**` | indirection, summary | the deeper nodes of a chain of references |
| fork summary | `.box**`, `._**` | inline, summary | all forks of a tree held in boxes or lists |

1. An inline step follows ownership. An indirection step follows a reference, which can lead back into the same owned region.
2. A place is a **summary** if its path has a summary step, a cell step, or if it is a whole arena that stands for one unknown cell. A summary names many locations. Other places are **precise** only when the analysis proves the singleton property of §1.4.

### 1.3 Normal form and absorption

A location has an allocation identity, a projection and a validity generation. A destroyed and recreated union payload starts a new generation. Reusing an address after freeing it produces a different identity. A field projection preserves the allocation. A box, list or arena owns its separate storage. Following a reference does not transfer ownership. Every actual subobject belongs to exactly one ownership tree, even when many references reach it.

For static analysis, normalize recursive paths to a finite family of names, as in `normalizeSegments` in `experiments/reference-checker/src/types.ts`.

1. A `*` step that enters a type that already occurs earlier on the path becomes `**`.
2. A `box` or `_` step that enters an inline-recursive type becomes `box**` or `_**`.
3. **Absorption.** A step that enters the type of an earlier summary on the path ends in that summary. A `**` summary absorbs any such step. An inline summary absorbs only a step of its own kind, without a `*` step in between.
4. A field of a whole arena is the whole arena, because the cell is unknown.

If a recursive projection reenters an existing summary, add an edge to that summary. A walk over the graph visits the edge even when the displayed path no longer has the original prefix. In particular a read of `t.Branch.box**.left` can reach holders in the enclosing summary. For each typed unit use finitely many roots, projections and allocation sites. Fold repeated shape states into summaries. A new invocation or iteration can add locations to a summary, never a new unbounded string of path steps.

### 1.4 What a place means at run time

`γ_t(p)` is the set of concrete locations represented by `p` at time `t`. A precise name denotes at most one location **per execution**. A list element summary, a repeated allocation site, a recursive summary and an unknown region may each represent many simultaneous locations. A single abstract name is insufficient evidence of precision.

`own(p)` includes the storage of `p` and the inline and owned projections reachable from it, including reentries. `⊑ᵢ` denotes this reflexive containment relation. Path prefixes implement it on ordinary trees. On summaries, use the graph. External targets, cells and hidden captures require the same coverage as locals. For any actual location reached by a well-typed projection the abstract projection must include a representative. If a target is unknown, use a summary covering all compatible storage, or reject.

### 1.5 Overlap and invalidation

`p ⋈ q` means *may overlap*. Include equal places, ancestor and descendant storage, summary reentries, and possible aliasing across roots. In particular, two different incoming parameter paths or two depths of a recursive chain are insufficient to establish disjointness. A proof of disjoint fields of the same stable object suffices. Overlap is symmetric. It need not be transitive.

A write changes contents. **Invalidation** ends the validity of existing addresses or projections. Freeing a box invalidates its payload, growing a list may invalidate every old element, and changing a union tag invalidates the old payload. Updating an integer in place preserves its address. Replacing a box in a borrowed slot preserves the slot and can invalidate the old box contents. `Kill(e)` overapproximates every location whose identity, storage or active projection may disappear at event `e`. `Kill` includes frame exits and implicit cleanup. A move invalidates the old inline value. Conservatively include its owned allocations unless their identities and every affected loan are explicitly transported.

### 1.6 Holders and the memory graph

1. A **reference position** of a type is a path inside a value of the type that holds a reference: `*T`, `&T`, `[]T`, `[&]T`, a closure, or a value of a type parameter (`listReferencePaths()`, `src/types.ts:396`). A closure and a type parameter count because their values may hold references that the checker cannot see.
2. A **holder** is a place at a reference position.
3. The **memory graph** has the places as nodes. It has two kinds of edges: a containment edge from `p` to each inline step `p.s`, and a points-to edge from `h` to each `t ∈ Pt(h)`.
4. The **reach** of a set of places is everything reachable from it through containment and points-to edges.

## 2. Abstract state

### 2.1 Storage, values and loans

A holder is a slot. The reference **value** in that slot carries an immutable loan identity. Taking a reference to a reference slot protects the slot itself. Reborrowing the target instead keeps the parent authority without borrowing the slot. A fresh borrow creates a fresh identity, including on each loop iteration. Moving a reference transfers its identity. Copying a shared reference preserves its authority. A unique capability cannot be copied. Overwriting a holder changes the value in that slot, without changing any already derived value. Identities are mathematical witnesses. A compiler can use the finite relations below.

For a concrete borrow through a reference, record the actual authorizing loan as its parent. The parent precedes the child. Direct borrows of owned storage start new trees. Chasing pointers in a cyclic data structure cannot create a cycle of loan identities. Each intermediate dereference is checked separately. Loading a reference from a field does not confer authority over everything that contained the field.

| Fact | Conservative meaning |
|---|---|
| `Pt(h)` | Possible targets of the value in `h`. Each concrete target lies within the owned extent of at least one represented target. |
| `Ln(h)` | Possible protections `(kind, target)` of that value. A unique loan excludes unrelated reads and writes. A shared loan excludes writes. |
| `Par(h)` | Possible dependencies on earlier reference values. These keep protections in use (§4), including through moves. |
| `Auth(v,h)` | Definite authority for a particular access via `v` with respect to the protection of `h` (§2.3). |
| `Mv` | Roots that may be uninitialized or consumed. |
| `Own` | Roots and temporaries that may still have a consumption obligation. Track the obligation through aggregate construction, transfers and exits. |

**Coverage.** Every initialized reference position that can be used, including those in opaque values, has a holder. For each possible target there is a covering loan at least as restrictive as the concrete protection. A `*T` or `[]T` contributes a shared loan, an `&T` or `[&]T` a unique loan. A closure, aggregate or type parameter carries each constituent loan and its actual capability, or a conservative summary. Use unique for unknown *conflicts* and require definite write capability for *access*. An absent holder is legal only for a definitely uninitialized, inactive or unreachable position. An empty set for an unknown reference would lose protection.

**Entry.** A program starts with empty maps. A body receives a symbolic caller state satisfying its contract. Bind each reference position `h` to its stable incoming region with `Pt(h) = {entry(h.*)}` and a corresponding loan in `Ln(h)`. Include nested holders to a fixed point. Give each incoming value authority for its own loan. Distinct arguments have no cross-authority unless the contract proves it. Import live caller protections or verify the body's effects against them at the call (§3.3). Track parameters with consumption obligations in `Own` and all uninitialized locals in `Mv`. Captures borrowed from an environment stay owned by the environment.

### 2.2 Keep dependencies

A borrow keeps the protections of the values it followed. When a parent slot changes or ends, retain the old loan facts needed by surviving children as immutable witnesses. A kept witness alone never permits reading a dead slot. An implementation may retain extra dependencies on current slots for conservatism. No exemption follows from that extra liveness.

### 2.3 Definite authority at a merge

For each particular access through a value `v`, a conflicting unique loan `h` may be bypassed only if in **each represented execution** the actual access uses that very loan or a descendant of it. The access must stay inside the granted target and within every permission on the derivation chain. A direct access has no such authority. A shared loan never authorizes a write, including a write through a unique reference reached through a shared view. An arena handle shares only the allocator interface under §3.3, which grants no access to existing cells by itself. Invalidation (§3.1) never uses this exemption.

One conservative implementation uses a matrix over tracked, single-valued reference positions and retained witnesses. A row is the set of loans definitely authorizing that value. Columns refer to the current values of slots, never to the spelling of a slot at some earlier time.

1. For a fresh root loan start with its own identity. For a reborrow inherit the final granting value's row and add the new identity. If several values may grant the loan, intersect their rows. Earlier path steps have their own checks. A move renames the corresponding row and column together. Copying a shared reference cannot introduce a write permission.
2. On overwrite, retire the old identity or preserve it separately if still needed. Forget the overwritten column in other rows before installing the new value. Never redirect a child's authority to a replacement. A weak update joins the old and new alternatives. Forget facts involving ambiguous summary slots unless proved for **all** represented pairs. Even `h = h` as a path spelling is insufficient for two different list elements.
3. At a join, align current positions and union `Pt, Ln, Par, Mv, Own`. Intersect `Auth`. A missing proof counts as false. If a certificate is conditional, retain separate alternatives and check the access in every one. Never take the transitive closure of a union of possible parent edges to grant access.
4. Distinct dynamic generations can share an abstract site. Fold old generations into a summary, retaining their possible protections and dropping unproved authority. A summary can still be accessed with a separately proved identity for the particular element. Otherwise reject a conflicting access.

For example, after `held = &keeper.*` followed by `keeper = &held.*`, the **new** keeper descends from held. The old keeper authorized held. The new one does not. A later write through held while the new keeper is live fails even if the two names were parents of one another on different paths.

**Why the matrix is conservative for precise slots.** Let `A[i,j]` be a bit for current values `vᵢ, vⱼ`. Its meaning is the implication

> If the bit is set, both slots are occupied and `vᵢ` is equal to or descended from `vⱼ` on every incoming execution.

Start with zero bits in empty slots. Installing a root clears the destination row and column and sets its diagonal. For a reborrow into `d` from `s`, snapshot row `s`, clear row and column `d`, then install the snapshot without bit `d` and set the new diagonal. Each inherited bit refers to an unchanged ancestor of the source, hence an ancestor of the new child. No older value descends from the fresh identity, including when `s = d`. Moving a value renames both coordinates after retiring the old destination. Ending a slot drops its row and column. The ancestry between surviving identities is unchanged, even if an intermediate slot disappeared. Intersecting matrices keeps only implications true on both predecessors. Induction therefore proves the implication for any finite sequence of these operations. This lemma covers precise unique slots. Shared copies, abstract summaries and caller effects must independently establish the implication or omit the affected bits.

### 2.4 Convergence

Compute an upper bound on incoming states per node. Order possible facts by inclusion and definite facts by reverse inclusion. Initialize nodes as unreachable, seed the entry and join each new incoming contribution with the stored state. Revisit successors on every change. Strong updates and moves may remove facts **within a transfer**. Only the accumulated bounds must grow in the analysis order.

Use a finite universe per unit, including a bounded set of materialized identities and summaries for older generations. Freeze the forward bounds before computing uses and liveness. Recheck all transfers, successors and permissions against the final bounds, including error and back edges. Require entry inclusion and closure of every outgoing state under the successor bound. An implementation that loses a proof must widen, recheck or reject. This gives termination of the finite ascending worklist and an inductive bound without assuming that each individual operation only adds facts.

## 3. Primitive operations on the MIR

Each typed MIR unit has explicit roots and a control-flow graph of ordered events. A source statement can contain several events. Every operand becomes a typed temporary before the next operand runs. Split at every possible failure, ownership transfer, action that can invalidate a place, and cleanup. An operation is accepted only if all its preconditions hold in every incoming state.

### 3.1 Common checks

**Availability.** Every root used to evaluate a path, including an index, a box pointer and a closure environment, must be initialized and outside `Mv`. Check each read of a temporary too. Only a whole-name destination can initialize or revive a consumed local without reading it. Still check the right-hand side first. A projection through a moved root always fails.

**Writability.** Writing a binding itself needs `var`. Fields, active payloads and owned box projections inherit the containing place's writability. Following a write reference or write slice supplies capability to write its target even when the binding is `val`. Every reference or slice crossed on that path must allow writes. A read step permanently limits the rest of the path to reads. Calling, copying, moving or returning a value cannot upgrade its capability. Moving an initialized `val` consumes it and does not require rebinding permission.

**Resolve(p, mode).** Validate availability, types, active cases and bounds. An inline step projects all current targets. Access any metadata used by the projection, including pointers, lengths and discriminants. A dereference uses its holder, checks access to the holder with the mode of the operation, then follows the holder's `Pt`. Keep all compatible subplaces of the referenced type via owned projections, including reentries. An opaque target stays whole if narrowing cannot be justified. Require coverage at each step. Return possible cells `C`, final granting values `V` and all traversed values `W`. For a direct place `V` is empty.

**Access(C, mode, V).** Check each possible target against each protection in `InUse` at this event. Disjoint accesses pass. For overlaps, apply the following table.

| Existing protection | Read | Write |
|---|---|---|
| Shared | allowed | rejected |
| Unique | require definite authority | require definite authority and write capability |

Definite authority requires the §2.3 certificate for every possible granting value on that alternative. A conflicting direct access fails. When evaluating the access itself, the selected value has its own identity, even on its last use. Access never grants authority based only on equal target addresses.

**Invalidate(e).** For every loan that must survive the event, reject if its target may be invalidated by `Kill(e)`. Include values being transferred out, returned, or kept in temporaries. End simultaneous dead loans first, after their final uses, including any destructor reads. Check every possible target against the dying **storage**, even if access to its owner was authorized. A parent can authorize a write to a live slot without authorizing the destruction of an object that a surviving child points into.

**Exercise(C, mode).** Before transferring a whole value or borrowing it, check the permissions the recipient could exercise. Visit every contained holder and its reachable loans. For each loan run `Access` through that holder, with write access only if the incoming mode permits writes and the loan is unique. Propagate the reduced capability along the path. Visit each (holder, mode) pair to a fixed point. Include closure captures, summaries and external holders. A read-only arena handle exposes the allocator interface, with existing cells reachable only via separate references. This conservative check supplements the callee checks. It cannot grant an exemption or replace invalidation checks.

### 3.2 The six primitives

All rows inherit §3.1, including availability and invalidation. An operation that frees or transfers storage must first check access to the affected owner as a write, even if the operation is implicit. Do not duplicate a unique reference or an owner when assembling, passing or unpacking an aggregate. Every transfer of an owner moves its obligation with it.

| Primitive | Checks | Transition |
|---|---|---|
| B · `Borrow(k,p)` | Resolve with read for shared, write for unique. Require writability for unique. Run `Access` and `Exercise` in that mode. | Fresh loan on the resolved targets of kind `k`. Keep `W`, inherit definite authority only from the actual granting value in `V`. A shared result cannot write. The special allocation contract in §3.3 can issue a fresh writer for a new cell without granting write access to any preexisting cell. |
| R · `Copy(p)` | Require a copyable type with no owner or unique capability. Resolve, access and exercise for read. | Copy all reference positions and dependencies, rebased to the result, preserving shared loans. |
| M · `Move(x)` | Require an available whole local or temporary, owned by this frame, outside borrowed captures. Check access as a write and exercise with write limit. Check invalidation of the old location. | Transfer contents and identities into the result, remove the source obligation, mark `x` consumed and remove its current contents. Preserve needed witnesses. |
| S · `Store(p,v)` | Require writability. Unless `p` is an entire local being initialized or rebound, require its root available. Check address computation after evaluating `v`. Check write access, forbid dropping a possible obligation, and check invalidation of old contents. | Install `v` with its obligations and loans. A definite overwrite of exactly one precise slot replaces its contents. Otherwise join the possible stores with unchanged alternatives. Apply §2.3 to authority. Only a definite whole-name store revives the name. |
| E · `End(N)` | Run cleanup first. Check invalidation of the dying names and their remaining owned storage. Require all explicit obligations discharged or transferred. | Expire slots and current identities, including temporaries, retaining only necessary historical facts. The same source name next iteration starts uninitialized. |
| C · `Call(f,args)` | Evaluate arguments left to right with B, R or M. Keep earlier temporaries through later evaluations. Check the reachable permissions and contract in §3.3. | Apply each possible success or failure effect. Hand off moved arguments exactly once. Materialize results and external stores before ending argument temporaries. |

`Declare` initializes a fresh slot exactly once without checking mutability of the destination. A strong update through a reference requires a definite singleton, with every alternative agreeing on the destination. A possibly aliased summary needs a weak update. Clearing old facts also requires updating or retaining every alias of that slot. When equality is unknown, update all may aliases weakly and forget affected authority. No write can erase another live loan merely by changing a path name.

### 3.3 Calls and frames

A signature is a contract over **entry values**. It can be checked once for every admissible entry state. Keep a snapshot of incoming regions, including aliases and nested targets. The checker may compute a conservative effect summary from types and the signature. It may also check a more precise summary against the body. An arrow alone only bounds targets.

**Arrow interpretation.** Resolve field, case, box and element projections by the same containment relation on both sides. A reference step follows its targets and narrows as in §3.1. A trailing `.*` on a structure or closure takes transitive reach of its embedded references. On a type parameter it takes the targets of the embedded references as specified by GN2. Preserve that distinction through substitution. A result cannot point into storage owned by a departing frame. Merely spelling `.*` on a by-value box fails this test. `new a.*` must designate a cell allocated in the specified arena during this call, distinct from every prior live allocation. Site reuse produces a summary.

**Callee obligations.** For every permitted alias pattern, trace and exit, check the body under the incoming permissions. Retain the pending return value through deferred statements. Check at the actual exit, after cleanup and before destroying the frame.

1. Every returned reference, including each capture, must be covered by an allowed result arrow, have a valid target and carry no more capability than its source. Transfer a returned owner and all its obligations. A returned borrow into an owner that will be destroyed is invalid.
2. Every surviving external holder must retain its old target or receive a covered target. Only a holder directly inside an authorized write parameter's referent can use that parameter's matching field arrow. Also check stores through nested references, moved arguments and captured references. Include arena edges as described below.
3. Record or bound all reads, writes, moves, invalidations, allocations and changes of capability on caller-visible storage, including transient effects undone before exit. A write permission never permits invalidating a surviving caller loan. Each effect must lie within the argument or capture capabilities used to perform it. The caller retains all unrelated memory and obligations.
4. Distinguish normal and error exits. Check external stores on both. No normal result exists on an error edge. Prove a recursive group against the assumed contracts of all members and validate every member. This justifies finite executions by induction on call depth, including finite prefixes of nonreturning calls.

**Caller obligations.** Use the argument snapshot to instantiate the same contract. Check possible intermediate accesses and invalidations against protected caller storage, keeping caller loans that cross the call. In the absence of a precise effect bound, assume every operation permitted by the arguments and captures, including replacement and relocation through write access. Reject if a safe frame cannot be established. When argument evaluation fails before entry, unwind already evaluated temporaries in their actual ownership state.

For each exit, compute all updates from the same snapshot. Join all allowed poststates. Weakly add each parameter arrow only to covered positions, retaining prior targets. Include new loan kinds, dependencies and possible aliasing, even when the target address stays the same. Revoke stale authority on every possibly updated position. A result receives covering loans for every allowed target. Preserve parent permissions **only** when guaranteed by all possible derivations, including intermediate reference fields. Otherwise keep their possible protections without granting authority. Transfer surviving loans before ending temporaries. Results and any outputs written through parameters must satisfy the same tests simultaneously. Distinct unique outputs may not duplicate a capability.

**Arenas.** Model the cell graph as a summary closed under internal links. A call may add edges into the same arena without an explicit external arrow only if the caller includes all such edges. Add all external edges allowed by an arena parameter's arrows and retain old ones. An unknown cell may reach any compatible cell and any external target of the arena. Maintain loan coverage for those edges. A hidden `#refs` summary contributes possible conflicts and never a blanket permission to bypass them. An allocation-only handle protects the lifetime of the arena and reads its interface. Its shared access covers the stable handle, while cell access requires a separate loan. Destruction or relocation of the arena invalidates the handle and cells. Allocation reads the allocator handle and mutates private allocation metadata. It adds fresh storage without relocating existing cells. If this stability is unavailable, check relocation as invalidation.

## 4. In use

Liveness is a backward **may** analysis over ordered events. Compute forward bounds first. A use concerns the current value at a slot, so a later use of a replacement need not keep its predecessor alive.

- **U1** includes each holder traversed while resolving a path, including address computations.
- **U2** includes every place and embedded holder read by a whole-value operation, including transfers, disposal, captures, implicit cleanup and the returned value's final handoff.
- **U3** includes the possible reach of call arguments and captures. Include all hidden uses from `Exercise` and the contract. Preserve the possible protections of suspended callers.

Include all summary reentries. A borrow uses the path and its granted permissions. It need not copy or read the old scalar target.

`Def(e)` includes only positions whose **old value** is definitely killed on every path of that event. A weak store never kills liveness. A definite strong store can kill the old destination, including through an alias when the proof of definite overwrite holds. A branch before a write, including a failing call, must bypass that definition. Split a node when uses and definitions interleave.

- `LiveOut(e) = ⋃ LiveIn(s)` for all successors `s`, including cleanup and back edges.
- `LiveIn(e) = Use(e) ∪ (LiveOut(e) − Def(e))`, with precise definitions covering their replaced inline subpositions.

Take the least fixed point. Immediately before a check, include the current operand uses, values needed by the remaining events and pending temporaries (L1). Close under embedded holders and targets of live loans (L2) and the earlier loan values kept by derivation (L3). This closure is `InUse`. Retain L3 conservatively. It may extend a protection and cannot create permission.

For `Invalidate`, trace the **surviving values** across the event, including a moved value's destination, pending returns and surviving external memory. Test their protections against the old storage before discarding facts. A final use by a destructor happens before its invalidation. A reference value that is dead and will never be observed may cease to protect storage. A loan moved to another slot remains protected for as long as that value is live. Every later use requires an unbroken chain of available values and transfers back to a checked creation.

## 5. Conditional safety argument

The claim covers well-typed, sequential MIR with checked bounds and active variants, valid entry states, stable allocation identities and verified summaries for foreign operations. Assume correct lowering of evaluation, ownership and cleanup on every edge. Unchecked foreign code, concurrency, unmodelled interior mutation and arbitrary forged addresses are outside this model.

For each reachable event the abstract state must include the concrete state. This is a simulation requirement on the implementation. Checking only the final verdict on a sample of programs cannot establish it.

| Invariant | Required fact |
|---|---|
| I1 · Unique exclusion | Every overlapping access during a live unique loan uses that loan or a permitted descendant. |
| I2 · Shared immutability | No overlapping write during a live shared loan. |
| I3 · Storage validity | Every surviving usable loan still refers to allocated, initialized storage with a valid projection. |
| I4 · Coverage | Each usable reference has a holder, a represented target and a covering protection, including across abstraction and calls. |
| I5 · Frame containment | All externally visible effects and surviving capabilities satisfy the contract. |
| I6 · Capability | Every access is authorized by its path. No operation upgrades a read capability. |
| I7 · Linear ownership | Each concrete resource has one current owner or has been consumed. No consumed value is used and no explicit obligation disappears. |
| I8 · Authority | Every exemption is justified by actual identity or derivation in every represented execution. |

### 5.1 Preservation obligations

Start from §2.1. Assume all incoming reachable configurations satisfy I3–I8. I1 and I2 are obligations on each transition.

1. **Access.** U1–U3 and the backward equations must include the concrete values used now or later before definite replacement. By I4, any conflicting loan has an abstract representative. Overlap must include this pair. The access table rejects the conflict unless I8 authorizes it. The separate path check establishes I6.
2. **Borrow, copy and move.** A new borrow uses the checked target and a fresh loan. It inherits only proven authority. Copy preserves shared protections. Move removes the source and transfers the value and obligation once. The destination participates in the invalidation test. These facts preserve I4, I7 and I8.
3. **Store and end.** Check write access before replacement. Retain every possible unaffected holder in a weak update. A strong update needs a definite overwrite and must retire old column facts. Check surviving loans against all disappearing storage. A consumed binding can be reinitialized, while projection into its old value is forbidden. Scope exit consumes, transfers or rejects outstanding obligations.
4. **Merge and repetition.** A concrete path enters through one incoming edge. Possible facts from that edge remain represented. A definite fact survives only if justified on that edge. Any lost identity can remove authority but cannot erase protection. Inductive edge closure in §2.4 covers loops.
5. **Call.** Instantiate the callee proof with the concrete entry snapshot. The checked effects protect the suspended frame at each intermediate step. The frame contract covers every surviving target, capability and obligation after cleanup, on both exits. Thus the joined caller poststate includes that outcome.

### 5.2 Consequences and limits

Given these obligations, a first use of invalidated storage would require either an unrepresented reference (I4), a missed intervening invalidation (I3), or a failure of availability or frame checking (I5/I7). A first unauthorized aliasing access contradicts I1, I2 or I8. Double consumption contradicts I7. On a completed explicit-mode exit every obligation of that frame has been discharged or transferred. This makes no claim that computations terminate or that a nonterminating computation releases its resources.

This argument depends on conservative projection, liveness, effects and identity tracking. §9 lists work needed to show that a particular checker realizes them. The rule map below is a design cross-reference, not a count of proved theorems.

## 6. Translation table

Each construct as MIR primitives. `B`, `R`, `M`, `S`, `E` and `C` are the primitives of 3.2. "Use" means section 4.

| Construct | Primitives |
|---|---|
| `val x = e;`, `var x = e;` | evaluate `e` into a value, then `Declare(x, value)` |
| `place = e;` | evaluate `e` first, then `S(place, value)` |
| `*p`, `&p` | `B(shared, p)`, `B(unique, p)` |
| `p.*` as a value | `R(p.*)` or, for a moving type, rejected by `M` (MV3). `Resolve` accesses the holder `p` with the same mode (PL2). |
| `x` as a value | `R(x)` if the type copies, `M(x)` if it moves |
| field `p.f` | a field step in `Resolve`. No access of its own. |
| `Box(v)` | aggregate: the holders of `v` at step `box` |
| `b.*` on a box | a box step in `Resolve`. The prototype also accesses `b` itself (section 8, D9). |
| `List(a, b)` | aggregate: the holders of each element merged at `_` |
| `items(l)`, `mutableItems(l)` | use `l`, then `B(shared, l._)` or `B(unique, l._)`. The second needs `writable(l)`. |
| `s[i]` | a `*` step through the slice holder `s` to `l._`. `i` is evaluated. |
| `append(l, v)` | Evaluate `v` first. Check availability, writability and write access to the list through its actual granting path. Check invalidation of the old buffer. Transfer `v` and weakly extend `l._`. |
| `for x in s { … }` | Move or copy `s` to a hidden slot. Each iteration borrows an element through the slice, checks the body and ends iteration locals. End the hidden slot on every exit. |
| `for x in drain(l) { … }` | Move `l` into a private iterator. Each successful step transfers one present element to `x` and removes it from the remainder. See §6.1. |
| `match p { C(x) => … }` | one branch per case. Each arm: `Declare(x, B(shared, p.C))`, or `B(unique, p.C)` for `match &p`. |
| `U.C(v)` | aggregate: the holders of `v` at step `C` |
| closure literal | aggregate. For each captured path `c` with mode `m`: `B(k(m), c)` at the closure's position for `c`, one after the other. For `[^x]`: `M(x)`. |
| closure body | a body whose parameters are the closure parameters (owned) and the captured roots (external, not owned). It has no arrows. |
| call `f(…)` of a closure | `C` through the implicit signature `f(self) -> self.*, self.*.*`. `Access(f, write)` if the closure writes, else `Access(f, read)`. The call uses the reach of the captures. |
| call `g(…)` of a function | `C`. A `^` argument is `M`. A `&` argument is `M` of the reference, or `B` for a reborrow `&w.*`. |
| generic call | type inference, then `C` with the substituted types. The signature still decides what `.*` on `T` means. |
| `free(x)`, `close(f)` | `M(x)` into a sink. The use reads `x` and every holder inside it (U2). |
| end of a block, loop body or arm | `E(names declared there)` after the deferred statements |
| `defer s`, `errdefer s` | a copy of `s` at each end of the scope. `errdefer` only at error exits. |
| `return e` | Materialize `e` in a pending result temporary. Run deferred statements and inner scope ends with the temporary live. Check the postcondition and surviving loans, transfer the result and end the frame. |
| `fail;` | Run the error cleanup path, verify external effects, discharge obligations and end the frame without returning a value. |
| `try g(…)` | `C`, plus an error edge right after the call. On that edge, earlier operands and the arguments are evaluated, later ones are not (EX4). |
| `Arena()`, `open()` | Fresh owned value. Attach the obligation appropriate to the type and mode. |
| `create(a, v)` | Evaluate `v` first. Require an available arena and owner-free payload. Check metadata access and freshness (§3.3). Weakly extend the cell summary, then borrow the new cell under its actual capability. |
| call with `-> new a.*` | C, including fresh allocation evidence and the cell's outgoing edges. Distinct calls at one site share a may summary. |
| `replace(&p, v)` | Evaluate `v` first. Check that `p` exists, is available and writable. Resolve once. Check write access, exercise the old value and check invalidation. Atomically exchange the two values and their obligations. The output owns the old value. |
| temporaries in expressions (R19) | Keep pending operands until their actual transfer or cleanup, including partial aggregates on error edges. |

### 6.1 Trusted operations with stronger contracts

`replace` and `drain` use the same permission and lifetime checks as ordinary accesses. They also require a conservation argument that an ordinary move out of a field cannot provide.

- `replace` has no intermediate observable hole and no failure edge between removal and installation. The replacement and returned value exchange ownership exactly once.
- `Take` is the private iterator's atomic removal operation. Require an exclusively owned remainder, a present element and no outstanding reference into storage invalidated by removal. Transfer that element once and strictly decrease the concrete remainder. A static element summary must cover every loan of the remainder, including loans it cannot distinguish from the removed one. Never use summary equality to exempt the returned element from all other elements. On each exit consume the remainder under its type's disposal rules. Reject an early exit with remaining explicit obligations unless a verified cleanup handles them.
- Private allocation, destruction and checked indexing also need their stated runtime contracts. A lowering without an implementation of a required contract must reject the construct.

## 7. Rule map

The last column describes the relationship to the revised model. “Mapped” identifies a check or lowering. It does not assert equivalence of accepted programs. “Policy” is an additional language restriction. “Contract” requires evidence from a lowering, type or runtime operation. “Difference” identifies a known divergence. Section 8 records the implementation separately.

| Rule | Old | Model location | Status |
|---|---|---|---|
| PL1 | R12 | §1.5 includes possible aliases and summary reentries beyond syntactic prefixes. | mapped |
| PL2 | R13 | `Resolve` in §3.1 ensures a `*` step accesses its holder with the mode of the operation. With L2 this makes loans deep. | mapped |
| PL3 | R11, R28, R43, R54 | `S`: strong only on one precise place (I4) | mapped |
| RF1 | R5, R11, R14 | transfers of `B`, `R`, `S`, and target union at merges (I4) | mapped |
| RF2 | R2, R20, R26 | `writable` (I6) | mapped |
| MV1 | R3, R18, R31, R35, R49 | A type moves if a copy would duplicate a unique loan (I1) or an owner (I7). | mapped (type) |
| MV2 | R3, R4, R16 | Availability, M and S allow reinitialization of a whole local only. | mapped |
| MV3 | R3, R18 | I7 with ownership tracked per name. A move out of a field would leave the container owning a moved part. `replace` is the atomic way out. | mapped |
| MV4 | R3 | `^` marks an `M` argument. A `&` argument is `M` of a reference. | mapped (type) |
| US1 | R6, R15 | liveness (section 4). Point 7 (K12) describes the prototype’s more conservative definition (D4). | mapped |
| US2 | R7, R6 | L2 | mapped |
| US3 | R19, R52 | temporaries are MIR locals (L1) | mapped |
| LK1 | R8, R3 | I2 | mapped |
| LK2 | R9 | I1 | mapped |
| LK3 | R9 | §2.3 definite authority. Arena membership alone grants no permission. | difference |
| LK4 | R57, R52, R53, R50, R29 | B records keep dependencies on values. `Exercise` checks escaping permissions. Authority follows the actual granting loan. | difference |
| LK5 | R59 | §2.3 forgets authority between ambiguous summary slots. The prototype rejects the store that would create the ambiguity. | difference |
| SC1 | R1, R10 | `E`, I3 | mapped |
| SC2 | R17 | `E` at the end of each iteration | mapped |
| FN1 | R21 to R24, R51 | §3.3 checks a body against its contract and requires a bound on intermediate effects. | contract |
| FN2 | R21 | §3.3 result coverage and frame exclusion after cleanup. | mapped |
| FN3 | R24, R28 | §3.1 uses the same owned projections for target narrowing and arrow coverage. | mapped (D3) |
| FN4 | R55, R36 | §3.3 defines transitive reach on aggregates | mapped |
| FN5 | R22 | §3.3 simultaneous weak effects on covered positions and arena closure. | contract |
| FN6 | R23 | U3 | mapped |
| FN7 | R52 | §3.3 argument handoff and result authority. L3 retains possible parent protections. | difference |
| HP1 | R25 to R27 | §3.1 accesses pointer metadata separately from disjoint payload fields. | difference |
| HP2 | R28 | the summary `_` | mapped |
| HP3 | R28 | `items` and `mutableItems` are `B` of `l._` | mapped |
| HP4 | R29 | a hidden holder and a `B` per iteration | mapped |
| HP5 | R30 | `append` is a write access to `l` | mapped |
| CL1 | R53, R31 | the closure literal is an aggregate of `B` | mapped |
| CL2 | R31, R35 | A closure type summarizes its loans and ownership: "writes" means it holds unique loans, "owns" means it holds an owner. Type rule from MV1 and I7. | mapped (type) |
| CL3 | R32 | calling exercises the captures' loans, so calling a writing closure is a write (I6, I1) | mapped |
| CL4 | R33, R38, R22 | Borrowed captures remain owned by their environment. Check all surviving effects including closure state. | contract |
| CL5 | R34 | the implicit signature `self.*, self.*.*`, and U3 | mapped |
| CL6 | R56 | a closure is a reference position (1.6), so I5 needs arrows for it | mapped |
| GN1 | R35 | a value of `T` is opaque: it may move and may hold references | mapped |
| GN2 | R36, R55 | §3.3 fixes the meaning of `.*` on `T` before substitution | mapped |
| GN3 | R32, R35 | a generic call is a plain `C` after substitution. Point 5 is a type rule. | mapped (type) |
| OW1 | R37 | I7, `E` | mapped |
| OW2 | R38 | the owner check of `S` (I7) | mapped |
| OW3 | R39 | `M` into a sink. K14 comes from U2. | mapped |
| OW4 | R39, R46 | graph construction | mapped |
| OW5 | R40 | Restrict resource positions for simplicity. | policy (type) |
| OW6 | R41 | §6.1 private remainder and atomic removal. | contract |
| OW7 | R42 | §6.1 atomic exchange. | contract |
| AR1 | R43 | §3.3 stable allocation and cell borrowing. The prototype also borrows the path. | difference |
| AR2 | R44, R51 | §3.3 requires evidence of freshness on all returns. | contract |
| AR3 | slice 10 decisions 3, 4 | §3.3 closes over internal edges and forbids exemptions based solely on arena membership. | difference |
| EX1 | R45 | §3.3 and §6 keep results live through deferred cleanup and check both exits. | mapped |
| EX2 | R46 | graph construction | mapped |
| EX3 | R47 | not about memory | type only |
| EX4 | R48 | the arguments are evaluated (`M`) before the call, so the error edge sees them moved | mapped |
| UN1 | R49 | the case step is inline. Only a write to the whole union changes the case, and that write overlaps every case. | mapped |
| UN2 | R50 | each arm is a `B` of `p.C` | mapped |
| RC1 | R54 | absorption (1.3) | mapped |
| RC2 | R55, R54 | §1.5 includes possible cycles in overlap. Depth cannot prove disjointness. | difference |
| ST1 | type pass | not about memory | type only |
| ST2 | slice 4, slice 9 | point 1 is not about memory. Point 2 is I7. | type only |

### 7.1 Decisions behind the differences

| ID | Choice |
|---|---|
| X1 | Keep L3 for now. It does not establish authority. |
| X2 | Allocation needs stable metadata and fresh storage. Borrowing all intermediate holders is optional additional strictness. |
| X3 | Separate the box pointer from its payload, and check both on retirement. |
| X4 | Use internal arena closure and explicit external edges. Hidden holders contribute conflicts. |
| X5 | Require the private `Take` contract of §6.1. |
| X6 | Keep the prototype's restriction on file positions as a policy. |
| X7 | Assume possible cycles of storage. Only derivation of fresh loan identities is acyclic. |

## 8. Prototype audit

These observations describe `experiments/reference-checker/src/checker.ts` at commit `f59126f` of [pull request 77](https://github.com/mario-nowak/matcha/pull/77). Line numbers refer to that snapshot. “Strict” describes a witnessed extra rejection. “Neutral” records an earlier comparison with the original draft and provides no equivalence guarantee. “Risk” requires a separate argument or a change.

| # | Code | Departure | Effect |
|---|---|---|---|
| D1 | `evaluateCreate()` (line 1116) | Takes `shared` loans on the holders on the way to the arena, not `Par` only. | strict (probe p10) |
| D2 | `evaluateClosureCall()` (line 1359) | (a) Sets `Par` but no keep loans. (b) Never releases the argument temporaries, so argument borrows last to the end of the statement. `evaluateCall()` releases them at line 1535. (c) Gives every target one loan kind, from the result type. (d) Builds the result from all captured holders, not from a signature. | (a) neutral under X1, (b) strict (probe p09), (c) strict, (d) neutral |
| D3 | `isWithinInline()` (line 67) and the return check (line 1602) against `narrowToType()` (line 1158). `resolveArrowInCallee()` (line 1768) against `resolveArrowInCaller()` (line 1226). | Two implementations of "inside" and of arrow resolution. The callee walks types. The caller walks the holders in the state. Review hole 1 came from a difference here. | neutral now, risk |
| D4 | `getDefinedPath()` (line 453) against `storeValue()` (line 918) | A strong store through a reference replaces targets, but liveness does not end. `Def` is smaller than the strong-store condition. | strict (K12) |
| D5 | `createParameterState()` (line 2027) | External roots use parameter paths and enter with empty loans. §2.1 requires incoming protection. An equivalent representation must explain frame authorization and preserve nested loans. | strict (K15), risk |
| D6 | `collectContributions()` and `listParents()` | Following `p.*.f.*` in a signature can lose the intermediate granting value `s.f`. Only a proven relation can restore it (§3.3). | strict (p05 and p06) |
| D7 | `classifyArenaCell()`, `collectArenaTargets()` and `accessCell()` | Arena-specific target collection and exemptions need proof against §3.3. | risk (X4) |
| D8 | `followHolder()` (line 763) | A missing holder means "no targets". This is sound only if every run-time reference has a holder in the state. FINDINGS.md slice 12 point 3 argues this for inactive union cases. The model needs it as a lemma. | risk |
| D9 | `resolvePlace()` (line 739) | A step through a box accesses the box cell itself with the operation's mode. | strict (K4, X3) |
| D10 | `evaluateClosure()` (line 1407), R56 decision 1, `readTypedValue()` (line 884) | A closure literal holds its loans at `closure.path/with/slashes`. A closure from a call holds them at the name itself. A read through a closure "stands for any value it holds". Three representations of "a closure is an aggregate of holders". The non-termination bug of slice 18 came from here. | neutral, risk |
| D11 | `drainBind` (line 1589) | `Take` copies the element's holders to the binding, but the summary `h._` keeps them, and the binding is not derived from them. So a write through a drained write reference conflicts with the summary. | strict (probe p07) |
| D12 | `accessCell()` | The prototype gives temporaries no parent exemptions. The model tracks them as ordinary holders. | possible extra rejection |
| D13 | `markReachableUses()` (line 1340) and `checkLeavingLoans()` (line 620) | U3 and `Exercise` walk the same reach with two separate walks. | neutral, risk |
| D14 | return check (line 1620) | Closure results use prefix containment against captures. Check the full implicit contract, including frame escape and capability. | risk |
| D15 | `collectExempt()` | Fixed after this snapshot. Possible parent paths plus descendant removal did not establish §2.3 after a join or rebinding. This was a hole. R58 now tracks definite permits, and R59 covers related elements of a summary. | was a hole (I8) |
| D16 | `requireNotConsumed()` and `isWritablePlace()` | The availability and writability checks for projected stores agree with the corrected §3.1. | regression cases in §9 |

### 8.1 Probes

The probes are in `experiments/reference-checker/examples/core-model/`. These observations refer to the prototype. Run `node scripts/check.ts examples/core-model/p05.mt` from `experiments/reference-checker` to inspect one.

1. **No hole found by these probes.** No probe was accepted while the interpreter reported an error. A later search found two holes behind D15. Both are fixed (R58, R59). See "Two holes in the exemption of R9" in `experiments/reference-checker/FINDINGS.md`.
2. Four new strict cases, each from a departure:

| Probe | Departure | Checker | Interpreter |
|---|---|---|---|
| p05: `val r = get(&s); r.* = 2; s.f.* = 3;` with `get(p: &S): &int -> p.*.f.*` | D6 | rejected by R9 on `r.* = 2` | no violation |
| p06: the same with `val r = &s.f.*;` | D6 | accepted | no violation |
| p07: `for w in drain(writers) { w.* = 5; }` with `writers = List(&x, &y)` | D11 | rejected by R9 | no violation |
| p09: `Pair { a = touch(&x), b = x }` with a closure `touch` | D2 (b) | rejected by R9 | no violation |
| p08: the same with a function `touch` | none | accepted | no violation |
| p10: `val c = createMutable(ar.*, 1); ar = &other; c.* = 2;` | D1 | rejected by R8 | no violation |
| p11: `val c = &ar.*; ar = &other; val d = c;` | none | accepted | no violation |

3. Probes p12 and p13 return a reference into a box inside a `^` parameter under `-> b.*`. Only the type rule of FN2 rejects them ("arrow points into the parameter itself"). The flow check alone would accept, because the callee's return check uses `⊑ᵢ` and `b.box ⊑ᵢ b`. The revised contract independently excludes a dying frame's owned storage.
4. Probes p14 to p17 let a closure result point into the closure. All are rejected where the interpreter breaks.

## 9. Validation and open obligations

Run `node scripts/check-core-model.mjs` from `experiments/reference-checker`. The script compares a finite authority matrix with explicit loan histories, checks weakening at joins and reuse of slots, and runs small source programs through the existing checker and interpreter. Since 2026-12-22, this is the checker for `path-model.md`, so some verdicts differ from the table in §8.1. Those programs exercise availability, writability, reborrowing, argument and result lifetimes, and error cleanup. The matrix experiment enumerates all 29 occupancy and ancestry states reachable with three unique slots, 519 enabled transitions and 841 ordered pairs of predecessor states. It compares transfers after each join to the two concrete continuations. A negative control checks that replacing intersection with union would admit unjustified ancestry. This concerns ancestry alone, independent of which source programs can produce those states. It does not execute the full model.

Before claiming soundness of a compiler, discharge these obligations.

1. Prove coverage of the concrete memory graph by normal forms, including summaries, opaque captures, generic substitution, arena links and cycles. Prove the validity of every strong update and every disjointness test.
2. Relate the implementation's representation of granting values to §2.3 at every access. Include branch joins, loop generations, recursion, moves and summary slots. If a must fact cannot be recovered, drop it.
3. Prove liveness includes every concrete use up to the last use of the same value. In particular check error edges during expression evaluation, pending results, deferred operations and hidden iterator state.
4. Verify the calling convention, effect bounds and runtime contracts of sections 3.3 and 6.1. Test failure before handoff, failure after a store, caller aliases and returned captures.
5. Establish a simulation between concrete MIR events and each abstract transfer. Validate the post-fixpoint and use that relation to discharge the hypotheses of §5. Mechanization would make the argument independently checkable.
