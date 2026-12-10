/-
Museloop 的四条关键不变量（规格 6.7 节，P0-093）。

幂等键唯一、租约互斥、事件只追加、审批未过不落库。
每条不变量都是一个可判定的布尔性质；定理给出「前提成立则性质成立」，
反例配置（`src/museloop/core/invariants/counterexamples.json`）由 `Museloop.Check`
喂进来复现违反。Python 侧与 Lean 侧读的是同一份配置，不会走偏。

标识符一律英文：Lean 的标识符语法不接受中文，代码标识符按项目规矩
也是英文。中文说明写在注释与程序输出里。
-/

import Std

namespace Museloop

/-- 一张任务票。`idempotencyKey` 为空表示这张票不是幂等派发来的。 -/
structure Task where
  id : String
  idempotencyKey : Option String := none
  deriving Repr, BEq, Inhabited

/-- 一条租约。`active` 为真才算占着任务。 -/
structure Lease where
  id : String
  taskId : String
  agentId : String
  active : Bool := true
  deriving Repr, BEq, Inhabited

/-- 一条事件。事件只追加：`seq` 定了以后内容就不许变。 -/
structure Event where
  seq : Nat
  id : String
  eventType : String
  aggregateType : String
  aggregateId : String
  /-- 事件载荷的指纹：内容变了指纹就变。 -/
  payloadFingerprint : String := ""
  deriving Repr, BEq, Inhabited

/-- 一条审批。`granted` 为真才算闸门放行。 -/
structure Approval where
  id : String
  gateName : String
  granted : Bool := false
  deriving Repr, BEq, Inhabited

/-! ### 性质一：幂等键唯一 -/

/-- 幂等键唯一：同一个幂等键不能挂到两张任务票上。 -/
def IdempotencyKeysUnique (tasks : List Task) : Bool :=
  decide ((tasks.filterMap Task.idempotencyKey).Nodup)

/-! ### 性质二：租约互斥 -/

/-- 租约互斥：同一张任务同一时刻只允许一个持有者。 -/
def LeaseHoldersExclusive (leases : List Lease) : Bool :=
  decide ((leases.filter (fun (l : Lease) => l.active) |>.map Lease.taskId).Nodup)

/-! ### 性质三：事件只追加 -/

/-- 事件序号严格递增。 -/
def SeqStrictlyIncreasing : List Event → Bool
  | [] => true
  | [_] => true
  | a :: b :: rest => a.seq < b.seq && SeqStrictlyIncreasing (b :: rest)

/-- 事件内容指纹。 -/
def eventFingerprint (e : Event) : String :=
  e.id ++ "|" ++ e.eventType ++ "|" ++ e.aggregateType ++ "|" ++ e.aggregateId ++ "|" ++ e.payloadFingerprint

/-- 基线里的事件一条都没被改写或删掉。 -/
def BaselinePreserved (current baseline : List Event) : Bool :=
  baseline.all (fun old =>
    current.any (fun e => e.seq == old.seq && eventFingerprint e == eventFingerprint old))

/-- 事件只追加：序号严格递增，且基线里的事件一条都没被改写或删掉。 -/
def EventsAppendOnly (current baseline : List Event) : Bool :=
  SeqStrictlyIncreasing current && BaselinePreserved current baseline

/-! ### 性质四：审批未过不落库 -/

/-- 审批未过不落库：写进去的每一道闸，对应审批都得是已放行。 -/
def ApprovalGated (approvals : List Approval) (writtenGateIds : List String) : Bool :=
  let granted := (approvals.filter (fun (a : Approval) => a.granted)).map (fun (a : Approval) => a.id)
  writtenGateIds.all (fun g => granted.contains g)

end Museloop

namespace Museloop

/-! ## 定理：性质在前提成立时必定为真 -/

/-- 事件序号严格递增时，追加一条更大的序号后仍然严格递增。 -/
theorem seqStrictlyIncreasing_append (events : List Event) (e : Event)
    (h : SeqStrictlyIncreasing events = true) (he : ∀ x ∈ events, decide (x.seq < e.seq) = true) :
    SeqStrictlyIncreasing (events ++ [e]) = true := by
  induction events with
  | nil => simp [SeqStrictlyIncreasing]
  | cons a rest ih =>
      cases rest with
      | nil =>
          show decide (a.seq < e.seq) && SeqStrictlyIncreasing [e] = true
          simp only [SeqStrictlyIncreasing, Bool.and_eq_true]
          refine ⟨he a (by simp), ?_⟩
          simp
      | cons b rest' =>
          show decide (a.seq < b.seq) && SeqStrictlyIncreasing (b :: rest' ++ [e]) = true
          simp only [Bool.and_eq_true]
          have hab : decide (a.seq < b.seq) = true := by
            have hh := h
            simp only [SeqStrictlyIncreasing, Bool.and_eq_true] at hh
            exact hh.1
          have hbrest : SeqStrictlyIncreasing (b :: rest') = true := by
            have hh := h
            simp only [SeqStrictlyIncreasing, Bool.and_eq_true] at hh
            exact hh.2
          refine ⟨hab, ?_⟩
          refine ih hbrest ?_
          intro x hx
          exact he x (by simp [hx])

/-- 幂等键两两不同时，幂等键唯一成立。 -/
theorem idempotencyKeysUnique_of_nodup (tasks : List Task)
    (h : (tasks.filterMap Task.idempotencyKey).Nodup) :
    IdempotencyKeysUnique tasks = true := by
  show decide ((tasks.filterMap Task.idempotencyKey).Nodup) = true
  exact decide_eq_true_eq.mpr h

/-- 活跃租约的任务两两不同时，租约互斥成立。 -/
theorem leaseHoldersExclusive_of_nodup (leases : List Lease)
    (h : (leases.filter (fun (l : Lease) => l.active) |>.map Lease.taskId).Nodup) :
    LeaseHoldersExclusive leases = true := by
  show decide ((leases.filter (fun (l : Lease) => l.active) |>.map Lease.taskId).Nodup) = true
  exact decide_eq_true_eq.mpr h

/-- 每道写进去的闸都有放行审批时，审批未过不落库成立。 -/
theorem approvalGated_of_granted (approvals : List Approval) (writtenGateIds : List String)
    (h : ∀ g ∈ writtenGateIds, ∃ a ∈ approvals, a.id = g ∧ a.granted = true) :
    ApprovalGated approvals writtenGateIds = true := by
  simp only [ApprovalGated, List.all_eq_true]
  intro g hg
  obtain ⟨a, ha, hga, hgr⟩ := h g hg
  have hmem : g ∈ (approvals.filter (fun (a : Approval) => a.granted)).map (fun (a : Approval) => a.id) := by
    refine List.mem_map.mpr ⟨a, ?_, hga⟩
    simp only [List.mem_filter]
    exact ⟨ha, hgr⟩
  exact (List.contains_iff_mem).mpr hmem

end Museloop
