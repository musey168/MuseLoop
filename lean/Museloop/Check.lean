/-
反例复现器（P0-093）。

读 `src/museloop/core/invariants/counterexamples.json`，把每条反例喂进
`Museloop.Invariants` 里的
四条性质，检查它确实复现出违反。跑法：

```
cd lean && lake exe check
```

输出与错误信息一律中文；标识符英文。
-/

import Lean.Data.Json
import Museloop.Invariants

open Lean

namespace Museloop.Check

/-- 反例配置文件的位置。

反例配置只有一份，放在 Python 侧（`src/museloop/core/invariants/counterexamples.json`），
Lean 这边读同一个文件，避免两份配置走偏。默认路径按 `lean/` 目录算。 -/
def defaultConfigPath : String := "../src/museloop/core/invariants/counterexamples.json"

/-- 取 JSON 对象的某个字段（字符串）。 -/
def getStr (j : Json) (key : String) : Option String :=
  match Json.getObjVal? j key with
  | .ok v => match Json.getStr? v with
    | .ok s => some s
    | .error _ => none
  | .error _ => none

/-- 取 JSON 对象的某个字段（数组）。 -/
def getArr (j : Json) (key : String) : Option (Array Json) :=
  match Json.getObjVal? j key with
  | .ok v => match Json.getArr? v with
    | .ok a => some a
    | .error _ => none
  | .error _ => none

/-- 取 JSON 对象的某个字段（自然数）。 -/
def getNat (j : Json) (key : String) : Option Nat :=
  match Json.getObjVal? j key with
  | .ok v => match Json.getObjValAs? v Nat key with
    | .ok n => some n
    | .error _ => none
  | .error _ => none

/-- 载荷的指纹：用整个载荷的压缩 JSON 当指纹，内容变了指纹就变。 -/
def payloadFingerprint (j : Json) : String :=
  match Json.getObjVal? j "payload" with
  | .ok v => Json.compress v
  | .error _ => ""

/-- 反例里的一条任务票。 -/
def readTask (j : Json) : Task :=
  {
    id := getStr j "id" |>.getD ""
    idempotencyKey := getStr j "idempotency_key"
  }

/-- 反例里的一条租约。 -/
def readLease (j : Json) : Lease :=
  {
    id := getStr j "id" |>.getD ""
    taskId := getStr j "task_id" |>.getD ""
    agentId := getStr j "agent_id" |>.getD ""
    active := match getStr j "status" with
      | some "已释放" => false
      | some "已过期" => false
      | _ => true
  }

/-- 反例里的一条事件。 -/
def readEvent (j : Json) : Event :=
  {
    seq := getNat j "seq" |>.getD 0
    id := getStr j "id" |>.getD ""
    eventType := getStr j "event_type" |>.getD ""
    aggregateType := getStr j "aggregate_type" |>.getD ""
    aggregateId := getStr j "aggregate_id" |>.getD ""
    payloadFingerprint := payloadFingerprint j
  }

/-- 反例里的一条审批。 -/
def readApproval (j : Json) : Approval :=
  {
    id := getStr j "id" |>.getD ""
    gateName := getStr j "gate_name" |>.getD ""
    granted := match getStr j "status" with
      | some "已放行" => true
      | _ => false
  }

/-- 反例要查的不变量名。 -/
inductive Invariant where
  | idempotency
  | lease
  | events
  | approval
  deriving Repr, BEq

def invariantName : Invariant → String
  | .idempotency => "幂等键唯一"
  | .lease => "租约互斥"
  | .events => "事件只追加"
  | .approval => "审批未过不落库"

def readInvariant (name : String) : Option Invariant :=
  if name == "幂等键唯一" then some .idempotency
  else if name == "租约互斥" then some .lease
  else if name == "事件只追加" then some .events
  else if name == "审批未过不落库" then some .approval
  else none

/-- 读一条反例配置，返回它的名字、要查的不变量与数据。 -/
def readCounterexample (j : Json) : Option (String × Invariant × Json) :=
  let name := getStr j "名称" |>.getD "未命名"
  let invariant := readInvariant (getStr j "不变量" |>.getD "")
  match invariant with
  | none => none
  | some inv =>
      match Json.getObjVal? j "数据" with
      | .ok data => some (name, inv, data)
      | .error _ => none

/-- 按不变量名判定反例数据是不是真的违反了这条不变量。 -/
def violates (inv : Invariant) (data : Json) : Bool :=
  match inv with
  | .idempotency =>
      let tasks :=
        (getArr data "任务" |>.getD #[]).toList.map readTask
      !IdempotencyKeysUnique tasks
  | .lease =>
      let leases :=
        (getArr data "租约" |>.getD #[]).toList.map readLease
      !LeaseHoldersExclusive leases
  | .events =>
      let events := (getArr data "事件" |>.getD #[]).toList.map readEvent
      let baseline := (getArr data "基线事件" |>.getD #[]).toList.map readEvent
      !EventsAppendOnly events baseline
  | .approval =>
      let approvals := (getArr data "审批" |>.getD #[]).toList.map readApproval
      let written := (getArr data "已写闸门" |>.getD #[]).toList.filterMap
        (fun j => Json.getStr? j |>.toOption)
      !ApprovalGated approvals written

/-- 跑一条反例，返回它复现出违反了没有。 -/
def reproduce (j : Json) : Option (String × Bool) :=
  match readCounterexample j with
  | none => none
  | some (name, inv, data) => some (name, violates inv data)

/-- 跑全部反例：每条都要复现出违反，否则算模型失败。 -/
def runAll (configPath : String) : IO UInt32 := do
  let raw ← IO.FS.readFile configPath
  let root : Json ← match Json.parse raw with
    | .ok v => pure v
    | .error e => throw (IO.userError ("反例配置解析失败：" ++ e))
  let cases := (getArr root "反例" |>.getD #[]).toList
  IO.println ("共读到 " ++ toString cases.length ++ " 条反例配置")
  let failures ← cases.foldlM (fun count j => do
    match reproduce j with
    | none =>
        IO.println "［反例无效］不认识的不变量，配置读不出来"
        return count + 1
    | some (name, ok) =>
        if ok then
          IO.println ("［已复现］" ++ name ++ "：违反成立")
        else
          IO.println ("［未复现］" ++ name ++ "：违反没成立，反例失效了")
        return count + (if ok then 0 else 1)) 0
  if failures == 0 then
    IO.println "全部反例都复现成功，模型与反例配置一致"
    return 0
  else
    IO.println ("有 " ++ toString failures ++ " 条反例没复现")
    return 1

end Museloop.Check

/-- 入口：读反例配置并复现。命令行参数给配置文件路径，不给就用默认的。 -/
def main (args : List String) : IO UInt32 := do
  let path := args.head?.getD Museloop.Check.defaultConfigPath
  Museloop.Check.runAll path
