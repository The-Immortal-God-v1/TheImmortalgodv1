# DATA_SCHEMA — ข้อมูลผู้เล่น, DataService และ Remote กลาง

> Issue #5 · เจ้าของ: คนที่ 1 (ฝ่ายโครงสร้างกลางและเศรษฐกิจ)
> เอกสารนี้เป็น "สัญญากลาง" ของทีม ถ้าจะเพิ่มหรือแก้ field หรือ Remote ให้แก้เอกสารนี้ใน PR เดียวกัน

## 1. โครงสร้างไฟล์

```text
src/shared/                      → ReplicatedStorage.Shared
  Config/DataConfig.luau         ค่าตั้งระบบเซฟ (SchemaVersion, ชื่อ DataStore, autosave, retry)
  Config/GameIds.luau            รหัสคงที่ + ชื่อไทย: เงิน, คุณสมบัติ, สำนัก, ยศศิษย์
  Config/DefaultProfile.luau     ค่าเริ่มต้นผู้เล่นใหม่
  Types/PlayerData.luau          ชนิดข้อมูล Profile และรายชื่อ section
  Net/init.luau                  Net: ใช้ Remote ทุกตัวผ่านโมดูลนี้
  Net/Remotes.luau               ทะเบียน Remote กลาง (เพิ่ม Remote ใหม่ที่นี่ที่เดียว)
  Net/Validate.luau              ตัวช่วยตรวจ input จาก client
  Net/RateLimiter.luau           จำกัดความถี่การเรียก Remote
  Util/Lifecycle.luau            ลำดับเริ่มระบบ Init → Start
  Util/Signal.luau, TableUtil.luau
src/server/                      → ServerScriptService.Server
  init.server.luau               บูต: สร้าง Remote แล้วเริ่มทุก service
  Services/DataService/          โหลด/เซฟ/แก้ข้อมูลผู้เล่น
    init.luau, DataStoreAdapter.luau, MockAdapter.luau, Migrations.luau, AdapterTypes.luau
src/client/                      → StarterPlayerScripts.Client
  init.client.luau               บูต: เริ่มทุก controller
  Controllers/DataController.luau  สำเนาข้อมูลผู้เล่นฝั่ง client (อ่านอย่างเดียว)
```

## 2. Profile (SchemaVersion 1)

ข้อมูลทั้งหมดของผู้เล่น 1 คนที่เซฟลง DataStore ชนิดเต็มอยู่ใน `Types/PlayerData.luau`

| Section | Field | ชนิด | ค่าเริ่มต้น | ความหมาย |
|---|---|---|---|---|
| (ราก) | `SchemaVersion` | number | 1 | เวอร์ชันโครงข้อมูล |
| `CharacterCreated` | — | boolean | false | สร้างตัวละครแล้วหรือยัง |
| (ราก) | `CreatedAt` | number | os.time() | เวลาที่สร้างข้อมูลครั้งแรก |
| `Identity` | `DisplayName`, `Age`, `Origin`, `Title` | string, number, string, string | "", 18*, "", "" | ตัวตนตัวละคร |
| `Talent` | `SpiritualRoot`, `Bone`, `Physique`, `Bloodline` | number 0–4 | 0 | คุณสมบัติ 4 สาย (0 = ไม่มี) |
| `QiCultivation` | `Realm`, `Stage`, `EXP` | number | 0, 0, 0 | สายปราณ: Realm 0 = มนุษย์, Realm ≥ 1 มี Stage 1–9 |
| `BodyCultivation` | `Realm`, `Stage`, `EXP` | number | 0, 0, 0 | สายกายา แยกจากปราณ |
| `Life` | `Hunger`, `Thirst`, `InjuryUntil` | number | 100, 100, 0 | ค่าชีวิตที่ต้องเซฟ (HP/Qi/Stamina เป็นค่า runtime ไม่เซฟ) |
| `Currency` | `GoldTael`, `SpiritStone`, `HighSpiritStone` | number (จำนวนเต็ม) | 100*, 0, 0 | เงิน 3 ระดับ |
| `Sect` | `Id`, `Rank`, `Contribution`, `JoinedAt`, `LeftAt`, `LastStipendAt`, `ContributionSinceStipend` | string, number… | "", 0, 0, 0, 0, 0, 0 | สำนัก (`""` = ไม่มี), ยศ 0–4, เวลารับเบี้ยเลี้ยงล่าสุด, Contribution ตั้งแต่รับรอบก่อน |
| `Inventory` | `Slots`, `NextUid` | array, number | {}, 1 | กระเป๋า แต่ละช่อง `{ ItemId, Quantity, Uid?, Quality?, Durability? }` |
| `Equipment` | `Weapon`, `Armor` | string | "", "" | Uid ของของที่ใส่อยู่ (`""` = ไม่ได้ใส่) |
| `KnownTechniques` | `[techniqueId] = true` | map | {} | วิชา/สกิลที่เรียนแล้ว |
| `SkillLoadout` | `[1..4] = skillId` | array | {"","","",""} | ช่องสกิล (`""` = ว่าง) |
| `Mastery` | `[masteryId] = { Level, EXP }` | map | {} | ความชำนาญ |
| `LearnedRecipes` | `[recipeId] = true` | map | {} | สูตรยา/แปลนอาวุธที่เรียนแล้ว |
| `Karma` | `Value`, `Bounty` | number | 0, 0 | ความดี/ชั่ว และค่าหัว |
| `Titles` | `[titleId] = true` | map | {} | ฉายาที่ปลดล็อก |
| `Counters` | `[counterId] = number` | map | {} | ตัวนับความก้าวหน้า เช่น `JobsCompleted` |
| (ราก) | `ProcessedTransactions` | map | {} | ภายใน DataService เท่านั้น: รหัสธุรกรรมที่ทำแล้ว (กันให้รางวัลซ้ำ) |

`*` = **[PROTOTYPE DEFAULT]** ไม่ได้มาจากเอกสาร Setting โลก ปรับได้ใน `Config/DefaultProfile.luau`

**รหัสคงที่** (`Config/GameIds.luau`) ห้ามเปลี่ยนหลังมีข้อมูลจริง เพราะถูกเซฟลง DataStore:
- เงิน: `GoldTael`, `SpiritStone`, `HighSpiritStone`
- คุณสมบัติ: `SpiritualRoot`, `Bone`, `Physique`, `Bloodline`
- สำนัก: `ImmortalSword` (เหนือ), `DivineMedicine` (ใต้), `HeavenlyDemon` (ตะวันตก), `MingDynasty` (ตะวันออก), `Buddhist` (ตะวันออกเฉียงเหนือ)

**ขอบเขตการฝึกตน** (`GameIds`, Issue #16) ทั้งสองสายมี Realm 0 = มนุษย์ธรรมดา และ Realm 1–9 แต่ละ Realm มี Stage 1–9 ทะลวงที่ Stage 9

| Realm | สายปราณ (`QiRealmNames`) | สายกายา (`BodyRealmNames`) |
|---|---|---|
| 0 | มนุษย์ธรรมดา | มนุษย์ธรรมดา |
| 1 | ก่อปราณ | หลอมเนื้อ |
| 2 | รวมปราณ | หลอมกระดูก |
| 3 | สร้างรากฐาน | หลอมโลหิต |
| 4 | แก่นทองคำ | กายาเหล็ก |
| 5 | วิญญาณแรกกำเนิด | กายาหยก |
| 6 | แปรเทพ | กายาทองคำ |
| 7 | หลอมสุญญตา | กายาจักรพรรดิ |
| 8 | มหายาน | กายาเทวะ |
| 9 | เทพอมตะ | กายาอมตะ |

**ฟังก์ชันแสดงผล:**
- `GameIds.realmName("Qi", 2)` ได้ `"รวมปราณ"`
- `GameIds.realmLabel("Body", 4, 7)` ได้ `"กายาเหล็ก ขั้น 7"`
- **ค่าคงที่:** `GameIds.MaxRealm = 9` และ `GameIds.StagesPerRealm = 9`

**การเก็บ ID ของระบบอื่น** (itemId, techniqueId, recipeId, masteryId ฯลฯ) เป็นของแต่ละระบบ ให้ใช้รูปแบบ `[%w_]+` ยาวไม่เกิน 64 ตัวอักษร เพื่อให้ `Net.Validate.id` ใช้ตรวจได้

## 3. วิธีใช้ DataService (server)

```lua
local DataService = require(script.Parent.DataService) -- จาก service อื่นใน Services/

-- อ่าน (ได้สำเนา)
local currency = DataService:Get(player, "Currency")

-- แก้ 1 section
DataService:UpdateSection(player, "Life", function(life)
    life.Hunger = math.min(100, life.Hunger + 25)
end)

-- แก้หลาย section แบบ all-or-nothing + กันทำซ้ำด้วย transactionId
local ok, reason = DataService:Update(player, { "Currency", "Inventory" }, function(d)
    if d.Currency.GoldTael < 15 then
        return false -- ยกเลิก ไม่มีอะไรถูกแก้
    end
    d.Currency.GoldTael -= 15
    table.insert(d.Inventory.Slots, { ItemId = "Mantou", Quantity = 1 })
    return true
end, "shop:" .. purchaseId)
```

| ฟังก์ชัน | คำอธิบาย |
|---|---|
| `Update(player, sections, mutator, transactionId?)` | แก้หลาย section คืน `(ok, reason)` |
| `UpdateSection(player, section, mutator, transactionId?)` | แก้ section เดียวที่เป็นตาราง |
| `Get(player, section)` | สำเนา section (nil ถ้ายังไม่โหลด) |
| `GetSnapshot(player)` | สำเนาทุก section + เลขเวอร์ชัน |
| `IsLoaded(player)` / `WaitForProfile(player, timeout?)` | เช็ก/รอโหลดเสร็จ |
| `SaveNow(player)` | เซฟทันที (yield) |
| `IsPersistent()` | true = DataStore จริง, false = Mock |
| `ProfileLoaded` | Signal `(player, isNew)` |
| `ProfileReleasing` | Signal `(player)` ก่อนเซฟครั้งสุดท้าย (handler ที่ไม่ yield ยัง Update ได้) |

**`reason` ที่เป็นไปได้:** `Ok`, `NotLoaded`, `Closed`, `Duplicate`, `UnknownSection`, `Yielded`, `Error`, `Aborted`, `TypeMismatch`

**กติกา**
- ห้ามเรียก `DataStoreService` ตรงจากที่อื่น
- `mutator` ห้าม yield ถ้า yield หรือ error ระบบจะยกเลิกทั้งหมด ข้อมูลไม่เปลี่ยน
- ตารางที่ `Get` คืนเป็นสำเนา แก้แล้วไม่มีผลกับเซฟ
- ห้ามเปลี่ยนชนิดของ section เช่น เปลี่ยนตารางเป็นตัวเลข ระบบจะยกเลิกและคืน `TypeMismatch`
- ทุกครั้งที่ `Update` สำเร็จ ระบบส่ง `DataChanged` ให้ client เจ้าของข้อมูลเอง

## 4. วิธีใช้ DataController (client)

```lua
local DataController = require(script.Parent.DataController) -- จาก controller อื่นใน Controllers/
DataController:WaitUntilReady()
local talent = DataController:Get("Talent")
DataController.Changed:Connect(function(section, value) ... end)
```

ข้อมูลฝั่ง client เป็นสำเนาอ่านอย่างเดียว ถ้าจะเปลี่ยนต้องขอ server ผ่าน Remote

## 5. Remote กลาง (Net)

**ทะเบียน:** `shared/Net/Remotes.luau` ถ้าใช้ชื่อที่ยังไม่ลงทะเบียน Net จะ error ทันที

| ชื่อ | ชนิด | ทิศทาง | Payload | เจ้าของ |
|---|---|---|---|---|
| `DataChanged` | RemoteEvent | S→C | `(section, value, version)` | DataService |
| `GetMyData` | RemoteFunction | C→S | `() -> { Sections, Versions }?` | DataService |
| `CurrencyExchange` | RemoteFunction | C→S | `(fromId, toId, fromAmount) -> (ok, reason, received)` | CurrencyService |
| `ShopBuy` | RemoteFunction | C→S | `(shopId, itemId, quantity) -> (ok, reason)` | ShopService |
| `BlackMarketUpgradeTalent` | RemoteFunction | C→S | `(talentId, fromTier) -> (ok, reason, newTier)` | ShopService |
| `SectJoin` | RemoteFunction | C→S | `(factionId) -> (ok, reason, requirementText?)` | SectService |
| `SectLeave` | RemoteFunction | C→S | `(confirm) -> (ok, reason)` | SectService |
| `SectRequestPromotion` | RemoteFunction | C→S | `() -> (ok, reason, rank)` | SectService |
| `SectClaimStipend` | RemoteFunction | C→S | `() -> (ok, reason, reward \| waitSeconds)` | SectService |
| `SectDonate` | RemoteFunction | C→S | `(itemId, quantity) -> (ok, reason, gained)` | SectService |
| `LifeSetSprint` | RemoteEvent | C→S | `(wantsSprint: boolean)` | LifeService |
| `LifeConsume` | RemoteFunction | C→S | `(itemId) -> (ok, reason)` | LifeService |
| `CultivationSetMeditating` | RemoteFunction | C→S | `(on) -> (ok, reason)` | CultivationService |
| `CultivationAbsorbStone` | RemoteFunction | C→S | `() -> (ok, reason, exp)` | CultivationService |
| `CultivationGetBreakthroughInfo` | RemoteFunction | C→S | `() -> { CanAttempt, Reason, Chance, Realm }` | CultivationService |
| `CultivationBreakthrough` | RemoteFunction | C→S | `(confirm) -> (ok, reason, { Success, Chance, LostExp, Realm }?)` | CultivationService |
| `BodyGetBreakthroughInfo` | RemoteFunction | C→S | `() -> { CanAttempt, Reason, Chance, Realm }` | BodyService |
| `BodyBreakthrough` | RemoteFunction | C→S | `(confirm) -> (ok, reason, { Success, Chance, LostExp, Realm }?)` | BodyService |
| `JobCancel` | RemoteFunction | C→S | `() -> (ok, reason)` | JobsService |
| `FishingReel` | RemoteFunction | C→S | `() -> (caught, reason, itemId?)` | FishingService |
| `CookingCook` | RemoteFunction | C→S | `(recipeId) -> (ok, reason)` | CookingService |
| `AlchemyStart` | RemoteFunction | C→S | `(recipeId) -> (ok, reason)` | AlchemyService |
| `AlchemyAdjust` | RemoteFunction | C→S | `("Stoke" \| "Cool") -> (ok, reason)` | AlchemyService |
| `AlchemyCancel` | RemoteFunction | C→S | `() -> (ok, reason)` | AlchemyService |
| `AlchemyClaim` | RemoteFunction | C→S | `() -> (ok, reason)` | AlchemyService |
| `RecipeLearn` | RemoteFunction | C→S | `(itemId) -> (ok, reason, recipeKey?)` | AlchemyService |
| `ForgingSelect` | RemoteFunction | C→S | `(blueprintId) -> (ok, reason)` | ForgingService |

**ขั้นตอนเพิ่ม Remote ใหม่**
1. เพิ่มชื่อและคำอธิบายใน `Net/Remotes.luau` ตั้งชื่อขึ้นต้นด้วยระบบของตัวเอง เช่น `ShopBuy`, `SectJoin`
2. เพิ่มแถวในตารางด้านบน
3. ฝั่ง server ใช้ `Net.onEvent` หรือ `Net.onInvoke` ซึ่งมี rate limit และกัน handler error ให้แล้ว
4. **ตรวจทุก argument** ด้วย `Net.Validate` ก่อนใช้
5. client ส่งแค่ความตั้งใจ ห้ามรับราคา ดาเมจ รางวัล หรือเวลาจาก client

```lua
-- server
Net.onEvent("ShopBuy", function(player, itemId, quantity)
    if not (Net.Validate.id(itemId) and Net.Validate.integer(quantity, 1, 99)) then
        return
    end
    -- ... ราคาอ่านจาก config ฝั่ง server เท่านั้น
end, { RateLimit = 5, RatePer = 1 })

-- client
Net.fireServer("ShopBuy", "Mantou", 2)
```

**Validate ที่มีให้:** `finiteNumber`, `number`, `integer`, `boolean`, `string`, `id`, `oneOf`, `vector3`, `direction`

## 6. นโยบายการเซฟข้อมูล

**Adapter ที่ใช้**
- **Studio** (ค่าเริ่มต้น): ใช้ **Mock** ข้อมูลอยู่แค่ใน session นี้ ⚠ ไม่ได้พิสูจน์การเซฟข้ามเซิร์ฟเวอร์หรือข้ามการเข้าเกม
- **Studio ทดสอบ DataStore จริง:** ตั้ง `UseRealDataStoreInStudio = true` และเปิด *Studio Access to API Services* ระบบจะใช้ store แยกชื่อ `PlayerData_STUDIO_TEST_v1` ไม่แตะข้อมูลผู้เล่นจริง
- **เซิร์ฟเวอร์จริง:** ใช้ `PlayerData_v1`

**Session lock**
- โหลดข้อมูลด้วย `UpdateAsync` แล้วเขียน lock ของเซิร์ฟเวอร์นี้ลงไปพร้อมกัน
- ถ้าเซิร์ฟเวอร์อื่นถือ lock อยู่ จะรอ 6 × 5 วินาที แล้วถ้ายังไม่ปล่อยจะ kick พร้อมข้อความ
- lock ที่เก่ากว่า 30 นาที ถือว่าเซิร์ฟเวอร์เดิมตายแล้ว ยึดได้
- autosave รีเฟรช lock ทุก 10 นาที แม้ข้อมูลไม่เปลี่ยน
- ถ้าเซฟแล้วพบว่า lock ไม่ใช่ของเรา ระบบจะหยุดเซฟและ kick ผู้เล่น ไม่เขียนทับ

**การป้องกันข้อมูลเสีย**
- **โหลดไม่สำเร็จ:** retry 5 ครั้ง แล้ว kick ผู้เล่น **ไม่สร้างข้อมูลเปล่าทับของเดิม**
- **ข้อมูลเวอร์ชันใหม่กว่าเซิร์ฟเวอร์:** ไม่โหลด kick และปล่อย lock โดยเขียนข้อมูลเดิมกลับไปเหมือนเดิม
- **field ที่ขาด:** เติมจาก `DefaultProfile` อัตโนมัติ
- **field ที่ชนิดผิด:** แทนด้วยค่าเริ่มต้นและพิมพ์ warn บอก path

**การเซฟ**
- **Autosave:** ทุก 120 วินาที เฉพาะคนที่ข้อมูลเปลี่ยน
- **ตอนออก/ปิดเซิร์ฟเวอร์:** เซฟและปล่อย lock ตอนผู้เล่นออก ส่วน `BindToClose` รอเซฟทุกคนนานสุด 25 วินาที

**กันการให้รางวัลซ้ำ**
- ส่ง `transactionId` ไปกับ `Update` ระบบจะทำได้ครั้งเดียว
- เก็บรหัสล่าสุดไว้ 200 รายการต่อผู้เล่น

## 7. การเปลี่ยนโครงข้อมูล

**เพิ่ม field ใหม่**
- เพิ่มใน `DefaultProfile` และ `Types/PlayerData.luau`
- ไม่ต้องเพิ่ม SchemaVersion เพราะระบบเติมให้อัตโนมัติ
- ถ้าเป็น section ใหม่ทั้งก้อน ให้เพิ่มใน `PlayerData.Sections` ด้วย

**เปลี่ยนชื่อ / ย้าย / เปลี่ยนชนิด / ลบ field**
1. เพิ่ม `DataConfig.SchemaVersion` ขึ้น 1
2. เขียน `Steps[เวอร์ชันเดิม]` ใน `Migrations.luau`
3. อัปเดตเอกสารนี้

**ห้ามเปลี่ยน** `DataStoreName` เพราะจะได้ store ใหม่ที่ว่างเปล่า

## 8. ลำดับเริ่มระบบ (Lifecycle)

- **Server:** ทุก ModuleScript ใน `src/server/Services/` ถูก `require` อัตโนมัติ ส่วน **client** ทำแบบเดียวกันกับ `src/client/Controllers/`
- **ลำดับ:** เรียง `Priority` จากน้อยไปมาก (ค่าเริ่มต้น 100) แล้วเรียก `Init` ทุกตัวก่อน จากนั้นเรียก `Start` ทุกตัว
- **Priority 0:** `DataService` และ `DataController` ใช้ค่านี้ จึงพร้อมก่อนระบบอื่น
- **`Init`:** เตรียมของเท่านั้น ห้าม yield นาน ถ้า `Init` ของตัวไหน error ระบบจะหยุดบูตทั้งหมด
- **`Start`:** รันใน thread ของตัวเอง yield ได้
- **เพิ่ม service ใหม่:** แค่สร้างไฟล์ใหม่ ไม่ต้องแก้ `init.server.luau` จึงไม่ชนกันใน PR

```lua
-- src/server/Services/ShopService.luau
local ShopService = { Priority = 50 }
function ShopService:Init() end
function ShopService:Start() end
return ShopService
```

## 9. ระบบเงิน 3 ระดับ (CurrencyService) — Issue #7

**อัตราแลก** (จากเอกสาร Setting โลก ห้ามแก้) อยู่ใน `Config/CurrencyConfig.luau`

| เงิน | รหัส | มูลค่า (ตำลึงทอง) |
|---|---|---|
| ตำลึงทอง | `GoldTael` | 1 |
| หินวิญญาณ | `SpiritStone` | 1,000 |
| หินวิญญาณระดับสูง | `HighSpiritStone` | 100,000 (= 100 หินวิญญาณ) |

**ใช้จาก service อื่น (server)**

```lua
local CurrencyService = require(script.Parent.CurrencyService)

CurrencyService:Add(player, "GoldTael", 30, "job:serve:" .. jobId)          -- ให้เงิน (กันซ้ำด้วย transactionId)
local ok, reason = CurrencyService:Spend(player, { SpiritStone = 1 }, "sect:join:" .. requestId)
CurrencyService:CanAfford(player, { GoldTael = 15 })
CurrencyService:Get(player) -- { GoldTael, SpiritStone, HighSpiritStone } (สำเนา)
```

**หักเงินพร้อมแก้ข้อมูลส่วนอื่นในครั้งเดียว** (เช่น ร้านค้า หักเงิน + เพิ่มของเข้ากระเป๋า) ให้ใช้ `CurrencyMath` ใน `DataService:Update`:

```lua
local CurrencyMath = require(ReplicatedStorage.Shared.Util.CurrencyMath)
DataService:Update(player, { "Currency", "Inventory" }, function(d)
    if not CurrencyMath.applySpend(d.Currency, { GoldTael = 15 }) then
        return false -- เงินไม่พอ: ไม่มีอะไรถูกแก้
    end
    table.insert(d.Inventory.Slots, { ItemId = "Mantou", Quantity = 1 })
    return true
end, "shop:" .. purchaseId)
```

**`CurrencyMath` (ใช้ได้ทั้ง server/client)**
- `canAfford(balance, costs)`
- `applySpend(balance, costs)` / `applyAdd(balance, id, amount)` / `applyExchange(balance, fromId, toId, fromAmount)` แก้ตารางเฉพาะตอนสำเร็จ
- `quoteExchange(fromId, toId, fromAmount)` คำนวณยอดที่จะได้ ใช้แสดงในหน้า UI ก่อนกดแลก
- `totalValueInGoldTael(balance)`

**กฎการแลกเงิน**
- แลกได้ทุกคู่ ทั้งขึ้นและลง จำนวนเป็นจำนวนเต็ม
- ต้องลงตัวพอดี เช่น ทอง 1,500 → หินวิญญาณ ได้ `NotDivisible` ต้องแลก 1,000 หรือ 2,000
- ไม่มีค่าธรรมเนียม ไม่มีปัดเศษ
- เงินไม่พอ (`Insufficient`) ต้องไม่ถูกหักเลย
- แต่ละชนิดมียอดสูงสุด 1e12 (`Overflow`) และแลกได้สูงสุด 1,000,000 หน่วยต่อครั้ง (`TooLarge`)

**จุดแลกเงิน**
- **คนที่ 4:** ติด tag `CurrencyExchangePoint` ที่ BasePart หรือ Model ใน Workspace
- **server:** ตรวจว่าผู้เล่นมีชีวิตอยู่ และยืนห่างจุดไม่เกิน 12 stud ถ้าไกลเกินได้ `TooFar` ถ้าไม่มีตัวละครหรือตายได้ `NoCharacter`
- **คนที่ 5 (UI):** เรียก `Net.invokeServer("CurrencyExchange", "GoldTael", "SpiritStone", 1000)` จะได้ `(ok, reason, received)` คืนมา ส่วนยอดเงินใหม่จะมาทาง `DataController.Changed("Currency")`

**`reason` ที่เป็นไปได้**
- จาก `CurrencyMath`: `Ok`, `InvalidCurrency`, `InvalidAmount`, `Insufficient`, `Overflow`, `SameCurrency`, `NotDivisible`, `TooLarge`
- จาก Remote: `InvalidRequest`, `TooFar`, `NoCharacter`
- จาก `DataService`: `NotLoaded`, `Closed`, `Duplicate` ฯลฯ

## 10. ไอเทม กระเป๋า ร้านค้า และตลาดมืด (ShopService) — Issue #10

### ไอเทม (`Config/ItemConfig.luau`)
ทุกค่าเป็น [PROTOTYPE DEFAULT] จาก FULL_PROTOTYPE_PROMPT

| Id | ชื่อ | ชนิด | ซ้อนได้ | ผล (`Effect`) | ราคาร้าน (ตำลึงทอง) |
|---|---|---|---|---|---|
| `Water` | น้ำดื่ม | Drink | 20 | Thirst +35 | 10 |
| `Mantou` | หมั่นโถว | Food | 20 | Hunger +25 | 15 |
| `Rice` | ข้าวสวย | Food | 20 | Hunger +40 | 25 |
| `GrilledFish` | ปลาย่าง | Food | 20 | Hunger +50 | 40 |
| `GrilledMeat` | เนื้อย่าง | Food | 20 | Hunger +60 | 50 |
| `BasicHealingPill` | โอสถรักษาขั้นต้น | Pill | 10 | HP +50 | 80 |
| `IronSword` | กระบี่เหล็ก | Weapon | ชิ้นเดียว (มี Uid) | PhysicalAtk +5 เมื่อใส่ | 300 |

**แต่ละไอเทมมี:** `StackLimit`, `Unique`, `SellPrice`, `Rarity`, `Effect` และ `Equip`
- `Effect` เป็นข้อมูลให้ระบบ "ใช้ไอเทม" อ่าน การกิน/ดื่ม/กินยาเป็นงานของคนที่ 2
- `SellPrice` ใส่ไว้ก่อน แต่**ยังไม่เปิดขายคืนร้าน**
- กระเป๋ามี 30 ช่อง [PROTOTYPE DEFAULT]

### กระเป๋า (`Util/InventoryMath.luau`, pure)
- **ฟังก์ชันอ่าน:** `count(inv, itemId)`, `freeSlots(inv)`, `canAdd(inv, itemId, qty)`
- **`applyAdd(inv, itemId, qty)`:** เติม stack เดิมก่อนแล้วเปิดช่องใหม่ ของชิ้นเดียวได้ `Uid` ใหม่จาก `Inventory.NextUid` ทุกชิ้น
- **`applyRemove(inv, itemId, qty)` / `applyRemoveUid(inv, uid)`:** สำหรับระบบที่ใช้หรือทำลายไอเทม
- **เหตุผลที่ได้กลับ:** `UnknownItem`, `InvalidQuantity`, `InventoryFull`, `NotEnoughItems`

### ร้านค้าในเมือง (ซื้ออย่างเดียว)
- **กำหนดร้าน:** ใน `Config/ShopConfig.luau` ตอนนี้มี `TownGeneral` ใช้ tag `Shop_TownGeneral`
- **ขั้นตอนซื้อ:** หักเงินและเพิ่มของใน `DataService:Update` ครั้งเดียว โดย**เช็กกระเป๋าก่อนหักเงิน** กระเป๋าเต็มจึงไม่เสียเงิน
- **จำกัด:** ซื้อได้ 1–99 ชิ้นต่อครั้ง และต้องยืนห่างจุดร้านไม่เกิน 12 stud

```lua
local ok, reason = ShopService:Buy(player, "TownGeneral", "Mantou", 2) -- server เรียกตรง (ไม่ตรวจระยะ)
-- client: Net.invokeServer("ShopBuy", "TownGeneral", "Mantou", 2) (ตรวจระยะ)
```

### ตลาดมืด (อัปเกรดคุณสมบัติ)
ราคาตามที่ทีมตกลง (ใช้ราคาของ Prompt แทน "หินวิญญาณระดับสูงทุกขั้น" ใน Setting โลก) อยู่ใน `ShopConfig.BlackMarket.TalentUpgradeCost`

| อัปเกรด | ราคา |
|---|---|
| 0 → 1 | 2 หินวิญญาณ |
| 1 → 2 | 10 หินวิญญาณ |
| 2 → 3 | 1 หินวิญญาณระดับสูง |
| 3 → 4 | 10 หินวิญญาณระดับสูง |

- **ทีละขั้นเท่านั้น:** ข้ามขั้นไม่ได้ เต็มที่ระดับ 4 แล้วจะได้ `MaxTier`
- **ป้องกันกดซ้ำ:** client ต้องส่ง `fromTier` (ระดับที่เห็นตอนกด) มาด้วย ถ้าไม่ตรงกับข้อมูลจริงจะได้ `StaleTier` และไม่หักเงิน
- **จุดตลาดมืด:** ใช้ tag `BlackMarket`
- **ยังไม่มี:** เงื่อนไข Karma/ชื่อแดงกับสิทธิ์เข้าตลาดมืด จะอยู่ใน Issue Karma

```lua
ShopService:GetTalentUpgradeCost(currentTier) -- ราคาไปขั้นถัดไป (nil ถ้าเต็ม)
-- client: Net.invokeServer("BlackMarketUpgradeTalent", "SpiritualRoot", 0) -> (ok, reason, newTier)
```

**`reason` ที่เป็นไปได้**
- `ShopBuy`: `Ok`, `InvalidRequest`, `UnknownShop`, `NotSoldHere`, `InvalidQuantity`, `TooFar`, `NoCharacter`, `InventoryFull`, `Insufficient` และเหตุผลจาก DataService
- `BlackMarketUpgradeTalent`: `Ok`, `InvalidRequest`, `UnknownTalent`, `StaleTier`, `MaxTier`, `TooFar`, `NoCharacter`, `Insufficient` และเหตุผลจาก DataService

**ใครต้องทำอะไรต่อ**
- **คนที่ 4:** ติด tag `Shop_TownGeneral` ที่ NPC ร้านค้า และ `BlackMarket` ที่ NPC ตลาดมืด
- **คนที่ 5:** อ่านรายการและราคาจาก `ShopConfig` / `ItemConfig` ได้ตรง ๆ ฝั่ง client แล้วเรียก Remote ด้านบน

## 11. ระบบสำนัก (SectService) — Issue #12

**ไฟล์:** `Config/SectConfig.luau` (ค่าตั้ง), `Util/SectMath.luau` (กติกาแบบ pure ใช้ได้ทั้ง server และ UI) และ `Services/SectService.luau`

### เกณฑ์เข้าสำนัก (ตาม Setting โลก ห้ามแก้)
| Id | สำนัก | ทิศ | เกณฑ์ | คุณสมบัติที่ใช้ประเมินยศ | tag NPC |
|---|---|---|---|---|---|
| `ImmortalSword` | สำนักกระบี่อมตะ | เหนือ | รากวิญญาณ ≥ 1 | SpiritualRoot | `Sect_ImmortalSword` |
| `DivineMedicine` | สำนักเทพโอสถ | ใต้ | รากวิญญาณ ≥ 2 **หรือ** รากวิญญาณ ≥ 1 + ร่างกาย ≥ 1 | SpiritualRoot | `Sect_DivineMedicine` |
| `HeavenlyDemon` | สำนักมารสวรรค์ | ตะวันตก | สายเลือด ≥ 1 | Bloodline | `Sect_HeavenlyDemon` |
| `MingDynasty` | ราชวงศ์หมิง | ตะวันออก | กระดูก ≥ 1 | Bone | `Sect_MingDynasty` |
| `Buddhist` | สำนักพุทธ | ตะวันออกเฉียงเหนือ | ร่างกาย ≥ 1 | Physique | `Sect_Buddhist` |

### การเข้าสำนัก
- **ลำดับการตรวจ:** ตรวจเกณฑ์ก่อน ถ้าไม่ผ่านได้ `NotEligible` พร้อมข้อความเกณฑ์ของสำนักนั้น และ**ไม่เสียเงิน**
- **ค่าสมัคร:** **1 หินวิญญาณ** หักเฉพาะตอนเข้าสำเร็จ ถ้าเงินไม่พอได้ `Insufficient`
- **อยู่ได้ทีละ 1 สำนัก:** ถ้ามีสำนักอยู่แล้วได้ `AlreadyMember`
- **ยศเริ่มต้น:** ทุกคนเริ่มที่ยศ 1 (ศิษย์สายนอก) และ Contribution 0

### ยศศิษย์ (แบบ Prompt ตามที่ทีมตกลง)
| ยศ | ชื่อ | ระดับคุณสมบัติของสำนัก | Contribution | เบี้ยเลี้ยง/ชั่วโมง |
|---|---|---|---|---|
| 1 | ศิษย์สายนอก | ≥ 1 | 0 | 500 ตำลึงทอง |
| 2 | ศิษย์สายใน | ≥ 2 | 100 | 1 หินวิญญาณ |
| 3 | ศิษย์หลัก | ≥ 3 | 500 | 3 หินวิญญาณ |
| 4 | ศิษย์สืบทอด | ≥ 4 | 2,000 | 5 หินวิญญาณ |

- **การเลื่อนยศ:** ผู้เล่นต้องกดขอเอง (`SectRequestPromotion`) และเลื่อนได้ครั้งละ 1 ขั้น ถ้าไม่ผ่านได้ `NeedTalent` / `NeedContribution` / `MaxRank` พร้อมยศเป้าหมาย
- **กรณีเทพโอสถ:** ประเมินยศจากรากวิญญาณ คนที่เข้าด้วยรากวิญญาณระดับ 1 + ร่างกาย จึงอยู่ได้แค่ยศ 1 จนกว่าจะอัปรากวิญญาณ
- **คำนวณล่วงหน้า:** UI ใช้ `SectMath.canPromote(sect, talent)` แสดงเงื่อนไขที่ยังขาดได้

### Contribution
- **บริจาคไอเทม:** `SectDonate` จะลบของออกจากกระเป๋าและเพิ่ม Contribution ในครั้งเดียว ตอนนี้รับ ข้าวสวย 2 / ปลาย่าง 4 / เนื้อย่าง 5 / โอสถรักษาขั้นต้น 8 ต่อชิ้น ของที่ไม่อยู่ในรายการได้ `NotAccepted`
  - **คนที่ 2:** เพิ่มสมุนไพร/แร่ใน `SectConfig.DonationValue` ได้เลยเมื่อมีไอเทมเหล่านั้นแล้ว
- **ระบบอื่นให้ Contribution:** `SectService:AddContribution(player, amount, transactionId?)` ได้เฉพาะคนที่มีสำนัก ถ้ายังไม่มีได้ `NotMember`

### เบี้ยเลี้ยง
- **รอบเวลา:** รับได้ทุก 3,600 วินาที นับฝั่ง server รอบแรกนับจากเวลาเข้าสำนัก ถ้ายังไม่ครบได้ `StipendNotReady` พร้อมวินาทีที่ต้องรอ
- **กัน AFK:** ต้องได้ Contribution ใหม่อย่างน้อย 10 ตั้งแต่รอบก่อน ถ้าไม่ถึงได้ `NeedActivity`
- **ป้องกันกดซ้ำ:** กดรับซ้ำทันทีได้ `StipendNotReady` จึงไม่ได้เงินซ้ำ

### ออกจากสำนัก
- **ต้องยืนยัน:** ส่ง `confirm = true` มาด้วย (UI ต้องเตือนก่อน) ถ้าไม่ส่งได้ `NeedConfirm`
- **ผลของการออก:** ยศ, Contribution และเวลาเบี้ยเลี้ยงรีเซ็ตทั้งหมด แต่**วิชาที่เรียนแล้ว (`KnownTechniques`) ยังอยู่**
- **เข้าสำนักใหม่:** ต้องรอ 24 ชั่วโมง (ใน Studio รอ 60 วินาที) ก่อนหน้านั้นได้ `RejoinCooldown`

### พันธมิตรพุทธ–หมิง (ตั้งรับ ไม่รุก)
- **ข้อมูล:** อยู่ใน `SectConfig.DefensiveAlliances`
- **ฟังก์ชันเช็ก:** `SectMath.areDefensiveAllies(a, b)` หรือ `SectService:AreDefensiveAllies(a, b)` ให้คนที่ 3 ใช้ตอนทำ AI ยาม: ยามของสำนักหนึ่งช่วยป้องกันอีกสำนักได้**เฉพาะตอนถูกโจมตีในเขตของตัวเอง** ไม่ไล่ตามไปโจมตี และไม่เปิดให้ตีพวกเดียวกัน

### Remote และ tag
- **ทุก Remote ของสำนักต้องยืนใกล้ NPC สำนัก** (ห่างไม่เกิน 12 stud)
  - `SectJoin` ใช้ NPC ของสำนักที่จะสมัคร
  - ตัวอื่นใช้ NPC ของสำนักตัวเอง ถ้ายังไม่มีสำนักได้ `NotMember`
- **คนที่ 4:** ติด tag `Sect_<FactionId>` ที่ NPC แต่ละสำนัก
- **คนที่ 5:** อ่าน `SectConfig` / `SectMath` ฝั่ง client เพื่อแสดงเกณฑ์ ราคา ยศ และเวลาเบี้ยเลี้ยง แล้วเรียก Remote

**`reason` ที่เป็นไปได้:** `Ok`, `InvalidRequest`, `UnknownFaction`, `AlreadyMember`, `NotEligible`, `RejoinCooldown`, `Insufficient`, `NotMember`, `NeedConfirm`, `MaxRank`, `NeedTalent`, `NeedContribution`, `StipendNotReady`, `NeedActivity`, `NotAccepted`, `InvalidQuantity`, `NotEnoughItems`, `Overflow`, `TooFar`, `NoCharacter` และเหตุผลจาก DataService

## 12. Karma ชื่อแดง และของตกเมื่อตาย (KarmaService, DeathService) — Issue #14

**ไฟล์:** `Config/KarmaConfig.luau`, `Util/KarmaMath.luau` (pure), `Services/KarmaService.luau`, `Services/DeathService.luau`, `server/Util/Zone.luau`
**ข้อมูลที่เซฟ:** `Karma.Value` และ `Karma.Bounty` ส่วนสถานะการต่อสู้ ดวล และถุงของ เป็น runtime ไม่ถูกเซฟ

### ตัวเลข ([PROTOTYPE DEFAULT] ตามที่ทีมตกลง)
| กติกา | ค่า |
|---|---|
| ชื่อแดง | Karma **ต่ำกว่า -30** |
| ฆ่าคนบริสุทธิ์ (Murder) | Karma -10, ค่าหัว +100 |
| ฆ่าคนชื่อแดง (Justice) | Karma +5 และค่าหัวของคนชื่อแดงถูกล้าง แต่ฆ่าคนเดิมซ้ำภายใน 10 นาทีไม่ได้ Karma |
| ป้องกันตัว (ผู้ตายลงมือก่อนภายใน 60 วิ) / ดวลที่ยินยอม | ไม่มีผล |
| เครดิตการฆ่า | ผู้เล่นที่ตีล่าสุดภายใน 15 วิก่อนตาย |
| ค่าหัวสูง | ≥ 500 |
| เสียของเมื่อตาย | 5% ปกติ / 15% ชื่อแดง / 25% ค่าหัวสูง |

**ชื่อแดงยังใช้ตลาดมืดได้** ตามที่ทีมตกลง

### เขตในฉาก (คนที่ 4 วาง Part ครอบพื้นที่แล้วติด tag)
- **`SafeZone`:** ผู้เล่นตีผู้เล่นไม่ได้ ถ้าคนตีหรือคนโดนตีคนใดคนหนึ่งอยู่ในเขตก็ห้าม ยกเว้นดวลที่ยินยอม
- **`RighteousTown`:** เมืองฝ่ายธรรมะ คนชื่อแดงที่เข้าเขตนี้จะเป็นเป้าของทหารยาม
- **การตรวจเขต:** ใช้กล่องตามขนาดและการหมุนของ Part จะซ่อน Part ก็ได้ (Transparency 1, CanCollide false)

### สำหรับระบบต่อสู้ (คนที่ 3)
```lua
local ok, reason = KarmaService:CanAttack(attacker, victim) -- ต้องเช็กก่อนทำดาเมจผู้เล่น→ผู้เล่น ("SafeZone" = ห้าม)
KarmaService:ReportDamage(attacker, victim)                 -- เรียกหลังทำดาเมจสำเร็จทุกครั้ง
KarmaService:SetConsensualDuel(a, b, true)                  -- ระบบดวลเรียกเมื่อทั้งสองยอมรับ / false เมื่อจบดวล
```
**AI ทหารยาม:** มีกฎและ API ให้แล้ว ส่วนตัว AI ยามเป็นงานของคนที่ 3
- **ดึงรายชื่อเป้า:** `KarmaService:GetGuardTargets()` คืน `{ { Player, Town } }`
- **ฟังสัญญาณ:** `RedNameEnteredTown(player, town)` และ `RedNameLeftTown(player)` ตรวจทุก 1 วินาที
- **พันธมิตร:** ใช้ร่วมกับ `SectService:AreDefensiveAllies` ได้

### ระบบอื่นให้ Karma
`KarmaService:AddKarma(player, amount, transactionId?)` ให้จากงานฝ่ายธรรมะ (หรือติดลบจากงานฝ่ายมาร) จำนวนเต็ม ไม่เป็น 0 และ |amount| ≤ 1000

### สำหรับ UI (คนที่ 5)
- attribute บน `Player`: `Karma` (number), `Bounty` (number), `RedName` (boolean) ใช้แสดงสีชื่อหรือป้ายค่าหัว

### การตาย (DeathService)
- **ตรวจจับ:** ฟัง `Humanoid.Died` ของผู้เล่นทุกคนเอง
- **เสียอะไร:** เฉพาะไอเทมที่**ซ้อนได้และไม่มี Uid** โดยเสีย `floor(จำนวนรวม × สัดส่วน)` ชิ้นต่อชนิด
  - ตัวอย่าง: ข้าว 40 ถ้วย ตายแบบปกติเสีย 2 ถ้วย, มีน้อยกว่า 20 ถ้วยไม่เสียเลย
- **ไม่เสีย:** สกิล คุณสมบัติ ขั้นพลัง เงิน ของชิ้นเดียว (อาวุธ/ชุดเกราะ) และของที่ใส่อยู่
- **ดวลที่ยินยอม:** ไม่เสียอะไรเลย
- **ถุงของ:** ของที่เสียกลายเป็นถุง (`Workspace.LootBags`) ที่จุดตาย มี ProximityPrompt "เก็บของ"
  - **ตายจาก PvP:** คนฆ่าเก็บได้คนเดียวใน 30 วิแรก หลังจากนั้นใครก็เก็บได้
  - **ตายจาก PvE:** เจ้าของเก็บคืนได้คนเดียว
  - **ถุงหายไป:** ใน 120 วิ หรือเมื่อเก็บหมด
  - **กระเป๋าไม่พอ:** เก็บได้เท่าที่ใส่ไหว ที่เหลืออยู่ในถุงต่อ
  - **ไม่มีของซ้ำ:** เก็บได้ครั้งเดียว เพราะคำนวณและ commit ใน `DataService:Update` ครั้งเดียว
  - **ข้อจำกัด:** ถ้าเซิร์ฟเวอร์ปิด ถุงที่ค้างอยู่จะหาย
- **Signal ให้ระบบอื่นฟัง:** `DeathService.PlayerDied(victim, killer?, kind?, lostItems)`
- **ยังไม่มีในงานนี้:** จุดเกิดใหม่และอาการบาดเจ็บหลังตาย เป็นงานของระบบชีวิต (คนที่ 2)

## 13. ระบบชีวิต (LifeService) — Issue #18

**ไฟล์:** `Config/LifeConfig.luau`, `Util/LifeMath.luau` (pure), `Services/LifeService.luau`, `client/Controllers/LifeController.luau`
**ตัวเลข:** [PROTOTYPE DEFAULT] ตาม Prompt หัวข้อ 7 ส่วนค่าที่ Prompt ไม่ได้ระบุ มีป้าย `[เสนอ]` ใน config

### ความหิว / หิวน้ำ (ลดต่อนาที ตามสถานะ)
| สถานะ | Hunger | Thirst | Stamina ฟื้น/วินาที |
|---|---|---|---|
| Idle | 1 | 1.5 | 4 |
| Walking | 1.5 | 2 | 2 |
| Running (วิ่งเร็ว) | 2 | 3 | — (ใช้ 3/วินาที) |
| Combat | 3 | 4 | — |
| Meditation | 1 | 1.5 | 5 |
| BodyTraining | 3 | 4.5 | — |
| Work | 2 | 3 | — |
| Rest | 0.5 | 0.75 | 20 |

- **ปรับ Stamina (#57):** ฝึกกายใช้มากขึ้น (ชก 10, ยกน้ำหนัก 20, แบกหิน 25, น้ำตก 1/วิ) และฟื้นช้าลง (ยืนเฉย 4, เดิน 2) ให้ฝึก 10–15 ครั้งแล้วต้องพัก นอนพักยังฟื้น 20/วิ

**กติกา**
- **ขอบเขตปราณช่วยลดความหิว:** อัตราลดคูณด้วยตัวคูณตามขอบเขต (Realm 0–9 = 100/95/90/75/50/35/20/10/5/0%) ขอบเขต 9 (เทพอมตะ) ไม่หิวเลย
- **หิวหรือหิวน้ำต่ำกว่า 40:** Stamina ฟื้นได้แค่ครึ่งเดียว
- **ต่ำกว่า 20:** ประสิทธิภาพการฝึกเหลือ 0.5 ถ้าเหลือ 0 ฝึกไม่ได้ และระบบยิง `NeedsDepleted`
- **ไม่มีการอดตาย**
- **การเซฟ:** Hunger/Thirst เซฟลง `Life` ทุก 10 วินาที ตอนกิน และตอนออกเกม
- **Stamina:** เป็นค่า runtime มีค่าสูงสุด `100 + 3 × ดัชนีกายา` (ดัชนี = `(Realm-1)×9 + Stage`) เต็มใหม่ตอนเกิด

### วิ่งเร็ว
- **บน PC:** กด Shift (`LifeController`) แต่ถ้ากำลังพิมพ์หรือกดบน UI จะไม่วิ่ง
- **บนมือถือ:** UI ต้องเรียก `LifeController:SetSprint(true/false)`
- **การทำงานฝั่ง server:**
  - ความเร็ว 16 → 24 และใช้ Stamina 3/วินาทีเฉพาะตอนขยับ
  - เริ่มวิ่งได้เมื่อมี Stamina ≥ 5 ถ้าหมดจะกลับเป็นเดินเอง
  - ถ้ามีสถานะอื่นตั้งไว้ (เช่น ทำงาน, นั่งสมาธิ) จะวิ่งเร็วไม่ได้

### กิน / ดื่ม / กินยา
- **วิธีใช้:** `Net.invokeServer("LifeConsume", itemId)` หรือ `LifeController:Consume(itemId)` ใช้ของ 1 ชิ้นตาม `ItemConfig.Effect` (Hunger / Thirst / HP)
- **การ commit:** ลบของและเพิ่มค่าใน `DataService:Update` ครั้งเดียว
- **กันใช้ซ้ำ:** ใช้ได้ห่างกันอย่างน้อย 1 วินาที (`Cooldown`)
- **ไม่มีผล:** ถ้าอิ่มอยู่แล้ว หรือ HP เต็มตอนกินยา จะได้ `NoEffect` และ**ไม่เสียของ**
- **`reason` ที่เป็นไปได้:** `Ok`, `InvalidRequest`, `UnknownItem`, `NotConsumable`, `Cooldown`, `NoCharacter`, `NoEffect`, `NotEnoughItems` และเหตุผลจาก DataService

### สำหรับระบบอื่น (server)
```lua
LifeService:SetActivity(player, "Meditation") -- ระบบนั่งสมาธิ/ฝึกกาย/งาน/ต่อสู้/พักผ่อน บอกสถานะ; nil = กลับไปตรวจจากการเคลื่อนที่
LifeService:TrySpendStamina(player, 15)        -- dash/parry/ฝึกกาย: false = ไม่พอ (ไม่หัก)
LifeService:CanTrain(player)                   -- false เมื่อหิวหรือหิวน้ำหมด
LifeService:TrainingEfficiency(player)         -- 1 / 0.5 / 0 ใช้คูณ EXP
LifeService:GetNeeds(player) / GetStamina(player)
LifeService.NeedsDepleted:Connect(function(player) end) -- หิว/หิวน้ำเพิ่งหมด → ยกเลิกสมาธิ/ฝึก
```

### สำหรับ HUD (คนที่ 5)
- attribute บน `Player`: `Hunger`, `Thirst` (ทศนิยม 1 ตำแหน่ง), `Stamina`, `MaxStamina`, `Activity`

## 14. สร้างตัวละคร ฝึกปราณ และทะลวงขั้น (CharacterService, CultivationService) — Issue #20

**ไฟล์:** `Config/CharacterConfig.luau`, `Config/CultivationConfig.luau`, `Util/CultivationMath.luau` (pure ใช้กับสายกายาได้ด้วย), `Services/CharacterService.luau`, `Services/CultivationService.luau`, `client/Controllers/CultivationController.luau`

### สุ่มคุณสมบัติตั้งต้น (ทีมตกลงแล้ว)
- **เมื่อไหร่:** สุ่มครั้งเดียวฝั่ง server ตอนเข้าเกมครั้งแรก (`CharacterCreated = false`) แล้วบันทึกใน `Update` ครั้งเดียวกัน จึง**สุ่มซ้ำไม่ได้**
- **ทั้ง 4 สายสุ่มแยกกัน ไม่มีการันตี:**

| ระดับ | 0 | 1 | 2 | 3 | 4 (อมตะ) |
|---|---|---|---|---|---|
| โอกาส | 60% | 30% | 7.9% | 2% | 0.1% |

- **ไม่มีคุณสมบัติเลย:** ประมาณ 13% ต้องไปซื้อที่ตลาดมืด
- **Signal:** `CharacterService.CharacterCreated(player, talent)`

### นั่งสมาธิ (กด R)
- **เริ่มได้เมื่อ:** มีชีวิต, ยืนนิ่ง, ไม่อยู่ในการต่อสู้, ไม่บาดเจ็บ และหิว/หิวน้ำยังไม่หมด
  - ถ้าไม่ได้: `NoCharacter` / `Moving` / `InCombat` / `Injured` / `TooHungry`
- **EXP:** ได้ทุก 10 วินาที = `10 × ตัวคูณรากวิญญาณ × ตัวคูณสถานที่ × ประสิทธิภาพจากความหิว`
  - **ตัวคูณรากวิญญาณ:** ระดับ 0/1/2/3/4 = 0.5/1/1.5/2/3
  - **ตัวคูณสถานที่:** ค่าสูงสุดจากเขตที่ยืนอยู่
    - Part ที่ติด tag **`CultivationSpot`** ใช้ attribute `Multiplier` (1–4) เช่น ธรรมชาติ 1.2, ลานสำนัก 1.5, ถ้ำ 2, เส้นชีพจรวิญญาณ 3
    - เขต **`ForbiddenLand`** = 4
    - ที่อื่น = 1
- **หลุดสมาธิเมื่อ:** ขยับ, โดนดาเมจ, หิว/หิวน้ำหมด, ตาย หรือระบบอื่นเปลี่ยนสถานะ (เช่น `Combat`)
- **สถานะ:** ระหว่างนั่งสมาธิตั้ง `LifeService:SetActivity("Meditation")` ให้เอง

### ขั้นพลังสายปราณ
- **มนุษย์ธรรมดา:** EXP ครบ 50 เข้า **ก่อปราณ ขั้น 1** แล้ว EXP เริ่มใหม่ที่ 0
- **ขั้น 1–8:** ขึ้นเองเมื่อ EXP ครบ EXP ที่เกินยกไปขั้นถัดไป
- **ขั้น 9:** EXP ตันที่ค่าที่ต้องใช้ แล้วต้องทะลวงขั้น ขอบเขต 9 ขั้น 9 (เทพอมตะ) คือสุดทาง
- **EXP ที่ต้องใช้:** `floor(100 × 2^(Realm-1) × (1 + 0.25 × (Stage-1)))` เช่น ก่อปราณ ขั้น 1 = 100, ขั้น 9 = 300, รวมปราณ ขั้น 1 = 200
- **Signal:** `CultivationService.Advanced(player, realm, stage)`

### ปราณสำหรับต่อสู้ (Qi)
- **แยกจาก EXP:** มีค่าสูงสุด `15 × ดัชนีปราณ` (มนุษย์ = 0 ใช้สกิลปราณไม่ได้) เข้าเกมได้เต็ม
- **การฟื้น:** นั่งสมาธิฟื้น 20% ของค่าสูงสุดต่อรอบ
- **คนที่ 3:** ใช้ `CultivationService:TrySpendQi(player, cost)` ถ้าไม่พอได้ `false` และไม่หัก

### ดูดซับหินวิญญาณ
- **ทำได้เมื่อ:** นั่งสมาธิอยู่
- **ผล:** ใช้ 1 หินวิญญาณ ได้ EXP ทันที `200 × ตัวคูณรากวิญญาณ`
- **ข้อจำกัด:** ห่างกันอย่างน้อย 5 วิ ถ้า EXP ตันที่ขั้น 9 จะได้ `ExpFull` และไม่เสียหิน

### ทะลวงขั้น
- **เงื่อนไข:** ขั้น 9 EXP เต็ม, ไม่อยู่ในการต่อสู้, ไม่บาดเจ็บ และต้องส่ง `confirm = true` (UI ต้องแสดงโอกาสและคำเตือนก่อน)
- **โอกาสสำเร็จ:** โอกาสพื้นฐานตามขอบเขต 1–8 = 90/80/70/60/50/40/30/20%
  - **+5% ต่อระดับ**รากวิญญาณที่เกินระดับ 1
  - **ตัวคูณสถานที่** ≥ 1.5 ได้ +5%, ≥ 3 ได้ +10%
  - **ขอบเขตโอกาส:** ไม่ต่ำกว่า 5% และไม่เกิน 100%
- **สำเร็จ:** ขึ้นขอบเขตถัดไป ขั้น 1 EXP 0
- **ล้มเหลว:**
  - เสีย EXP 10% (ขอบเขต 1–3) / 20% (4–6) / 30% (7–8)
  - บาดเจ็บ 120 วิ (`Life.InjuryUntil`) ระหว่างนี้นั่งสมาธิและทะลวงไม่ได้
  - **ขอบเขตใหญ่ไม่ตกลง**
- **ยังไม่มีในงานนี้:** ยาช่วยทะลวง (รอระบบปรุงยา) และทดสอบสายฟ้าในขั้นสูง (ต้องใช้ระบบต่อสู้/VFX)

### สำหรับ HUD (คนที่ 5)
- attribute บน `Player`: `QiRealm`, `QiStage`, `QiExp`, `QiExpRequired`, `Qi`, `MaxQi`, `Meditating`, `QiExpPerTick`, `InjuredUntil`
- **ชื่อขั้น:** ใช้ `GameIds.realmLabel("Qi", realm, stage)`
- **เรียกจากปุ่ม/มือถือ:** `CultivationController:ToggleMeditating()`, `:AbsorbSpiritStone()`, `:GetBreakthroughInfo()`, `:Breakthrough()`

## 15. ฝึกร่างกาย (BodyService) — Issue #22

**ไฟล์:** `Config/BodyConfig.luau`, `Services/BodyService.luau` ใช้ `CultivationMath` และ `LifeService` ร่วมกับสายปราณ
**ตัวเลข:** [PROTOTYPE DEFAULT] ตาม Prompt หัวข้อ 7, 9 ส่วนค่าที่ Prompt ไม่ได้ระบุ มีป้าย `[เสนอ]` ใน config

### จุดฝึก (คนที่ 4 วาง Part แล้วติด tag server สร้าง ProximityPrompt ให้เอง)
| tag | ท่า | Body EXP ฐาน | Stamina | cooldown |
|---|---|---|---|---|
| `Body_PunchPost` | ชกเสาไม้ | 1 | 10 | 1 วิ |
| `Body_LiftWeights` | ยกน้ำหนัก (กดค้าง 1 วิ) | 3 | 20 | 2.5 วิ |
| `Body_RockPickup` → `Body_RockDrop` | แบกหินวิ่ง: ยกที่จุด A แล้ววางที่จุด B ห่างอย่างน้อย 20 stud ภายใน 90 วิ | 5 (ตอนวาง) | 25 (ตอนยก) | — |
| `Body_Waterfall` (Part ครอบพื้นที่) | ฝึกใต้น้ำตก กดเริ่ม/หยุด ต้องยืนอยู่ในเขต | 12 ต่อ 10 วิ | 1 ต่อวินาที | — |

- **Body EXP:** `ฐาน × ค่าเฉลี่ยตัวคูณ (กระดูก, ร่างกาย) × ตัวคูณสถานที่ × ประสิทธิภาพจากความหิว`
  - **ตัวคูณคุณสมบัติ:** ระดับ 0–4 = 0.5/1/1.5/2/3 ค่าเดียวกับสายปราณ
  - **ตัวคูณสถานที่:** Part ที่ติด tag `BodyTrainingSpot` ใช้ attribute `Multiplier` เช่น ค่ายทหารหมิง 1.5, ลานวัดพุทธ 1.5 ส่วนเขต `ForbiddenLand` = 4
- **ระหว่างฝึกและหลังฝึก 5 วิ:** นับเป็นสถานะ `BodyTraining` หิว 3 / หิวน้ำ 4.5 ต่อนาที
- **ระหว่างแบกหิน:** เดินช้าลงเหลือ 0.85 เท่า
  - client (`CarryPropController`) แสดงก้อนหินระหว่างมือของผู้เล่นที่ `CarryingRock = true` ทุกคน (ผู้เล่นอื่นเห็นด้วย) หายเมื่อวาง/หล่น (#55)
- **ฝึกไม่ได้เมื่อ:** ล้า (`Overtrained`), บาดเจ็บ (`Injured`), อยู่ในการต่อสู้ (`InCombat`), นั่งสมาธิอยู่ (`Meditating`) หรือหิว/หิวน้ำหมด (`TooHungry`)

### กล้ามเนื้อล้า (Overtraining)
- **ติดเมื่อ:** ฝืนฝึกตอน Stamina ไม่พอค่าท่านั้น จะติดกล้ามเนื้อล้า **60 วิ**
- **ผล:** เดินช้าเหลือ 0.6 เท่า (ผ่าน `LifeService:SetSpeedModifier`) และฝึกกายไม่ได้
- **หายเร็วขึ้น:** ระหว่างพักผ่อน (สถานะ `Rest`) หายเร็วขึ้น 4 เท่า ยาฟื้นฟูยังไม่มี รอระบบปรุงยา
- **เข้าเกมใหม่ไม่หาย:** เวลาหายเก็บใน `Counters.OvertrainedUntil`

### ขั้นพลังกายา
- **กติกาขั้น:** เหมือนสายปราณ มนุษย์ 50 EXP เข้า**หลอมเนื้อ ขั้น 1** ขั้น 1–8 ขึ้นเอง และขั้น 9 ตัน
- **ทะลวงขั้นกายา:** `BodyGetBreakthroughInfo` / `BodyBreakthrough(true)`
  - **โอกาสสำเร็จ:** ใช้สูตรเดียวกับสายปราณ แต่ใช้ระดับ**กระดูกหรือร่างกายที่สูงกว่า**
  - **ล้มเหลว:** เสีย EXP 10/20/30% และบาดเจ็บ 120 วิ
- **โบนัสจากกายา:**
  - **Max HP:** `100 + 20 × ดัชนีกายา` อัปเดตทันทีเมื่อขึ้นขั้น และตอนเกิดใหม่
  - **Max Stamina:** `100 + 3 × ดัชนีกายา` อยู่ใน LifeService แล้ว
- **Signal:** `BodyService.Advanced(player, realm, stage)`, `Trained(player, kind, ok, reason, exp)`

### สำหรับระบบอื่น
```lua
BodyService:GrantBodyExp(player, 5, "job:delivery") -- งานแบกของส่ง/ขุดแร่: รวมไม่เกิน 60 EXP ต่อนาที คืน EXP ที่ได้จริง
BodyService:IsOvertrained(player)
LifeService:SetSpeedModifier(player, "ชื่อระบบ", 0.8)  -- ปรับความเร็วเดิน (nil = ลบ) ตัวคูณทุกตัวคูณกัน
```

### สำหรับ HUD (คนที่ 5)
- attribute บน `Player`: `BodyRealm`, `BodyStage`, `BodyExp`, `BodyExpRequired`, `OvertrainedUntil`, `CarryingRock`, `WaterfallTraining`, `BodyTrainResult`
  - `BodyTrainResult` เป็นผลล่าสุด เช่น `"Ok:+3"`, `"Overtrained"`, `"Cooldown"`
- **ชื่อขั้น:** `GameIds.realmLabel("Body", realm, stage)`

## 16. งานในเมือง เตียงพัก และหลังตาย (JobsService, RestService) — Issue #24

**ไฟล์:** `Config/JobsConfig.luau`, `Services/JobsService.luau`, `Config/RestConfig.luau`, `Services/RestService.luau`
**ตัวเลข:** [PROTOTYPE DEFAULT] ตาม Prompt หัวข้อ 7–8 ส่วนค่าที่ Prompt ไม่ได้ระบุ มีป้าย `[เสนอ]` ใน config

### งานในเมือง (คนที่ 4 วาง Part แล้วติด tag server สร้าง ProximityPrompt ให้เอง)
| งาน | ขั้นตอน (tag) | ค่าจ้าง |
|---|---|---|
| เด็กเสิร์ฟ | `Job_ServeOrder` รับออเดอร์ → `Job_ServeKitchen` รับจาน → `Job_ServeTable` เสิร์ฟ (**โต๊ะที่สุ่มมอบหมาย**) | 30 ตำลึงทอง |
| เลี้ยงม้า | `Job_StableFeed` หยิบอาหาร → `Job_StableHorse` ดูแลม้า กดค้าง 3 วิ (**ม้าที่สุ่มมอบหมาย**) | 40 ตำลึงทอง |
| แบกหามส่งของ | `Job_DeliveryPickup` แบกลัง (มีลังติดตัว เดินช้า 0.9) → `Job_DeliveryDrop` ส่ง (**ปลายทางที่สุ่มมอบหมาย**) | 75 ตำลึงทอง + Body EXP 5 |

**กติกา**
- **ทำทีละงาน:** ทำได้ทีละงาน และต้องทำตามลำดับขั้น ถ้าไม่ได้ได้ `AlreadyWorking` / `WrongStep`
- **จุดที่ได้รับมอบหมาย:** ต้องไปจุดที่ระบบสุ่มให้เท่านั้น ถ้าผิดจุดได้ `WrongTarget`
- **กันโกง:**
  - **ระยะ:** ต้องยืนห่างจุดไม่เกิน 10 stud
  - **กันวาร์ป:** เวลาระหว่างขั้นต้อง ≥ `ระยะทาง ÷ 32` วินาที ไม่งั้นได้ `TooFast`
- **ทำครบ:**
  - จ่ายเงินครั้งเดียวต่องาน (`CurrencyService:Add` พร้อม transactionId ของงานนั้น)
  - เพิ่ม `Counters.JobsCompleted` และ `Counters.Jobs_<Kind>`
  - งานแบกของให้ Body EXP ผ่าน `BodyService:GrantBodyExp`
  - ลังสินค้า (`JobCrate`) เชื่อมไว้ระหว่างมือ ตรงกับท่าแบก (#55: เดิมลอยเหนือหัว)
- **ไม่ได้อะไรเลยถ้า:** ยกเลิก (`JobCancel`), ตาย, ออกเกม, เกิน 180 วิ หรือมีสถานะอื่นมาแทน เช่น ต่อสู้
- **สถานะ:** ระหว่างทำงานเป็น `Work` (หิว 2 / หิวน้ำ 3 ต่อนาที)
- **สำหรับ UI:** attribute บน `Player`
  - `JobKind`, `JobPay`
  - `JobStepText` บอกว่าต้องทำอะไรต่อ
  - `JobTarget` (Vector3) ตำแหน่งเป้าหมายสำหรับลูกศรนำทาง
  - `JobResult` ผลล่าสุด เช่น `Started`, `Completed`, `Fail:TooFast`

### เส้นนำทางงาน (ฝั่ง client) — Issue #43
**ไฟล์:** `src/client/Controllers/JobGuideController.luau` อ่าน attribute ข้างบนอย่างเดียว ไม่แตะ server

- **ตอนรับงาน** (`JobTarget` มีค่า) จะแสดง:
  - **เส้นสีทอง** จากเท้าผู้เล่นไปจุดของขั้นถัดไป + ลำแสงตั้งขึ้นที่จุดหมาย
  - **ป้ายที่จุดหมาย:** ขั้นถัดไป + "อีก N เมตร" (อัปเดตทุก 0.2 วิ, เห็นได้ถึง 1000 studs) ไม่ได้ตั้งให้มองทะลุสิ่งกีดขวาง เพราะแบบนั้นยืนยันใน Studio ไม่ได้
  - **แถบบอกงาน** กลางจอด้านบน: "งาน: ชื่องาน · ค่าจ้าง N ตำลึง" / "ขั้นถัดไป: ..."
- **ขั้นเปลี่ยน:** เส้นย้ายไปจุดใหม่เอง (server เปลี่ยน `JobTarget`) ขั้นที่ได้รับมอบหมายชี้ไปจุดที่ถูกสุ่มให้จริง
- **งานจบ / ยกเลิก / ตาย / หมดเวลา:** server ลบ attribute ทุกอย่างจึงหายเอง
- **เกิดใหม่:** ต่อเส้นเข้าตัวละครใหม่ให้เอง
- ของทั้งหมดสร้างใน client (ใต้ Camera และ PlayerGui) ผู้เล่นคนอื่นไม่เห็น
- **ข้อจำกัด:** ขั้นที่ไม่ได้มอบหมาย (เช่น ขั้นแรกของงาน) server ชี้ไป Part แรกที่ติด tag นั้น ถ้ามีหลายจุดอาจไม่ใช่จุดที่ใกล้สุด

### เตียงพักโรงเตี๊ยม (tag `Inn_Bed`)
- **ราคาและเวลา:** จ่าย **30 ตำลึงทอง** แล้วนอนพัก **15 วิ** (สถานะ `Rest`)
- **ระหว่างนอน:**
  - Stamina ฟื้น 20 ต่อวิ (ครบแล้วเต็ม)
  - Overtraining หายเร็วขึ้น 4 เท่า
  - ถ้านั่งสมาธิอยู่จะหยุดให้
- **นอนครบ:** **HP เต็ม และหายบาดเจ็บ**
- **เลิกพักกลางคัน:** ขยับห่างเกิน 4 stud, โดนดาเมจ หรือสถานะเปลี่ยน จะเลิกพักทันทีโดย**ไม่คืนเงิน**
- **ใช้ไม่ได้เมื่อ:** กำลังทำงาน (`Working`) หรืออยู่ในการต่อสู้ (`InCombat`)
- **สำหรับ UI:** `Resting`, `RestEndsAt`, `RestResult`

### หลังตาย
- **เกิดใหม่:** ที่ SpawnLocation ที่ติด tag **`VillageSpawn`** (หมู่บ้าน)
- **บาดเจ็บ 90 วิ:** เก็บใน `Life.InjuryUntil` เข้าเกมใหม่ไม่หาย ยกเว้นตายในดวลที่ยินยอม
- **ผลของบาดเจ็บ:** ทั้งหลังตายและหลังทะลวงขั้นล้มเหลว
  - เดินช้าลงเหลือ 0.8 เท่า
  - นั่งสมาธิ, ฝึกกาย และทะลวงขั้นไม่ได้
  - หายได้เร็วขึ้นถ้านอนเตียงโรงเตี๊ยม
- **ยังไม่มีในงานนี้:** ยารักษาบาดเจ็บ (รอระบบปรุงยา)

## 17. เก็บสมุนไพร/ขุดแร่ ตกปลา และทำอาหาร — Issue #26

**ไฟล์:** `Config/GatheringConfig.luau`, `Services/GatheringService.luau`, `Services/FishingService.luau`, `Services/CookingService.luau` และไอเทมใหม่ใน `Config/ItemConfig.luau`
**ตัวเลข:** [PROTOTYPE DEFAULT] ส่วนจำนวนที่ได้ เวลาเกิดใหม่ และเวลากดค้าง เป็นค่า `[เสนอ]` ใน config

### ไอเทมวัตถุดิบใหม่
| Id | ชื่อ | ความหายาก | ราคาขาย (ยังไม่เปิดขาย) |
|---|---|---|---|
| `SpiritGrass` | หญ้าวิญญาณ | 1 | 4 |
| `RedGinseng` | โสมแดง | 1 | 6 |
| `JadeLotus` | บัวหยก | 2 | 15 |
| `MoonOrchid` | กล้วยไม้จันทรา | 3 | 40 |
| `BloodLingzhi` | เห็ดหลินจือโลหิต | 3 | 45 |
| `IronOre` | แร่เหล็ก | 1 | 5 |
| `SpiritJade` | หยกวิญญาณ | 2 | 20 |
| `StarIron` | เหล็กดารา | 3 | 50 |
| `RawFish` | ปลาดิบ | 1 | 20 |
| `SpiritCarp` | ปลาคาร์ปวิญญาณ | 2 | 80 |
| `RawMeat` | เนื้อดิบ (ล่าสัตว์ อยู่ใน Issue ถัดไป) | 1 | 15 |

### จุดเก็บสมุนไพร/ขุดแร่ (คนที่ 4 วาง Part ติด tag `Gather_<ItemId>` เช่น `Gather_IronOre`)
- **การเก็บ:** server สร้าง ProximityPrompt **กดค้าง** (1.5–4 วิ ตามชนิด) ได้ของเข้ากระเป๋าจริงแบบสุ่มจำนวน
- **จุดหมด:** Part โปร่งใส, attribute `Depleted = true`, prompt ปิด จนเกิดใหม่ตามเวลา (45–360 วิ ตามความหายาก)
  - **เก็บได้คนเดียวต่อรอบ:** ตรวจ ให้ของ และปิดจุดในจังหวะเดียว ไม่มี yield คั่น
- **กระเป๋าเต็ม:** ได้ `InventoryFull` และ**จุดยังไม่หมด**
- **ขุดแร่:** ได้ Body EXP 2 ผ่าน `BodyService:GrantBodyExp` (มีเพดานต่อนาที)
- **ตัวนับ:** `Counters.HerbsGathered` และ `Counters.OreMined`
- **จุดหายาก:** ความหายาก ≥ 2 ควรวางในพื้นที่เสี่ยงหรือดินแดนต้องห้าม
- **สำหรับ UI:** `GatherResult` เช่น `"Ok:IronOre:2"` หรือ `"Fail:InventoryFull"`

### ตกปลา (Part ติด tag `Fishing_Spot`)
- **ขั้นตอน:**
  1. กด **"ตกปลา / ดึงเบ็ด"** เพื่อเหวี่ยงเบ็ด (`FishingState = "Waiting"`)
  2. สุ่มรอ 3–8 วิฝั่ง server จนปลากิน (`FishingState = "Bite"`)
  3. ต้องกด**อีกครั้ง** (หรือ Remote `FishingReel`) ภายใน 1.5 วิ
- **ผล:**
  - ดึงทันได้ **ปลาดิบ 95%** หรือ **ปลาคาร์ปวิญญาณ 5%** จำนวน 1 ตัว
  - กดก่อนปลากินได้ `TooEarly` กดช้าไปได้ `Missed` (ปลาหลุดทั้งคู่)
- **เลิกตก:** ขยับห่างเกิน 6 stud หรือตาย
- **ตกไม่ได้เมื่อ:** กำลังทำงานหรืออยู่ในการต่อสู้
- **ตัวนับ:** `Counters.FishCaught`
- **สำหรับ UI:** `FishingState` (แสดง "!" ตอน `Bite`) และ `FishingResult`

### ทำอาหาร (Part ติด tag `Cook_Stove`)
| สูตร | วัตถุดิบ | ได้ |
|---|---|---|
| `GrilledFish` | ปลาดิบ 1 | ปลาย่าง 1 (Hunger +50) |
| `GrilledMeat` | เนื้อดิบ 1 | เนื้อย่าง 1 (Hunger +60) |

- **กดที่เตา (กดค้าง 2 วิ):** ทำสูตรแรกที่มีวัตถุดิบ หรือใช้ Remote `CookingCook(recipeId)` เพื่อเลือกสูตรเอง (ต้องยืนใกล้เตา)
- **การใช้วัตถุดิบ:** ลบวัตถุดิบและเพิ่มอาหารใน `Update` ครั้งเดียว
  - **ขาดวัตถุดิบ:** ได้ `Missing:<itemId>:<จำนวนที่ขาด>`
  - **กระเป๋าเต็ม:** ยกเลิกทั้งหมด**วัตถุดิบไม่หาย**
- **ตัวนับ:** `Counters.MealsCooked`
- **สำหรับ UI:** `CookResult`

**ยังไม่มีในงานนี้:**
- **ขายของคืนร้าน:** ยังไม่เปิดตามที่ตกลงไว้ ใส่ราคาขายไว้แล้ว
- **ความชำนาญ (Mastery):** อยู่ใน Issue ปรุงยา/ตีเหล็ก
- **ล่าสัตว์ (เนื้อดิบ):** รอระบบต่อสู้

## 18. ปรุงยา ตีเหล็ก และความชำนาญ (Mastery) — Issue #28

**ไฟล์:**
- Config: `MasteryConfig`, `AlchemyConfig`, `ForgingConfig`
- Util: `MasteryMath`, `AlchemyMath`
- Services: `MasteryService`, `AlchemyService`, `ForgingService`
- แก้เพิ่ม: `ItemConfig`, `GatheringConfig` (ฟืน), `GatheringService` (ตัวนับฟืน), `LifeService` (ผลยาพิเศษ), `CultivationService`, `BodyService`, `RestService`

**ตัวเลข:** [PROTOTYPE DEFAULT] ตาม Prompt หัวข้อ 12 ส่วนสูตร ผลยา เวลา และโอกาส เป็นค่า `[เสนอ]` ใน config

### ความชำนาญ (MasteryService ที่เดียว)
- **12 สาย:** Sword, Spear, Fist, QiControl, BodyTraining, Alchemy, Blacksmithing, Herbalism, Mining, Fishing, Cooking, Hunting
- **เลเวล:** 1–100, `RequiredEXP(level) = floor(50 × level^1.5)`
- **ตัวคูณ:** 1.0 ที่เลเวล 1 ถึง **1.5** ที่เลเวล 100 (`MasteryService:GetMultiplier`)
- **ข้อมูล:** section `Mastery[id] = { Level, EXP }` (ยังไม่มี = เลเวล 1) และ attribute `Mastery_<Id>` = เลเวล
- **ได้ EXP อัตโนมัติจากกิจกรรมที่สำเร็จ** (ฟัง Signal ของระบบเดิม):

| กิจกรรม | สาย | EXP |
|---|---|---|
| เก็บสมุนไพร | Herbalism | 6 |
| ขุดแร่ | Mining | 6 |
| ได้ปลา | Fishing | 10 |
| ทำอาหาร | Cooking | 8 |
| ใช้จุดฝึกกายสำเร็จ | BodyTraining | 2 |
| ขึ้นขั้นปราณ | QiControl | 20 |
| ปรุงยาสำเร็จ | Alchemy | 25 |
| ตีอาวุธสำเร็จ | Blacksmithing | 30 |

- **คนที่ 3:** Sword/Spear/Fist/Hunting ให้เรียก `MasteryService:AddExp(player, "Sword", amount, transactionId?)` จากระบบต่อสู้ แล้วใช้ `GetMultiplier` คูณดาเมจ (`MasteryMultiplier` ในสูตรดาเมจของ Prompt)

### ปรุงยา (Part ติด tag `Alchemy_Furnace`)
| สูตร | วัตถุดิบ | ช่วงไฟ | ได้ | รู้ตั้งแต่เริ่ม |
|---|---|---|---|---|
| `BasicHealingPill` | หญ้าวิญญาณ 2, โสมแดง 1 | 40–65 | โอสถรักษาขั้นต้น (HP +50) | ✅ |
| `QiGatheringPill` | หญ้าวิญญาณ 3, บัวหยก 1 | 45–65 | โอสถรวมปราณ (EXP ปราณ +150) | ✅ |
| `BodyRefiningPill` | โสมแดง 3, แร่เหล็ก 1 | 50–70 | โอสถหลอมกายา (Body EXP +120) | ✅ |
| `RecoveryPill` | หญ้าวิญญาณ 2, โสมแดง 2 | 40–60 | โอสถฟื้นฟู (หายล้า + หายบาดเจ็บ) | ✅ |
| `BreakthroughPill` | บัวหยก 2, กล้วยไม้จันทรา 1, เห็ดหลินจือโลหิต 1 | 55–70 | โอสถทะลวงขั้น (+15% โอกาสทะลวงปราณครั้งถัดไป ภายใน 10 นาที) | ❌ เรียนจาก `Recipe_BreakthroughPill` |

- **เริ่มปรุง:** กด **"ปรุงยา / เติมไฟ"** ที่เตา (สูตรแรกที่รู้และมีวัตถุดิบ) หรือ Remote `AlchemyStart(recipeId)` เพื่อเลือกสูตร
  - **ล็อกวัตถุดิบทันที:** เอาออกจากกระเป๋าตอนเริ่ม และต้องมีที่ว่างพอสำหรับยาที่อาจได้ ไม่งั้นได้ `InventoryFull` และวัตถุดิบไม่หาย
  - **1 คน 1 session, 1 เตาใช้ได้ทีละคน** (`AlreadyBrewing`, `FurnaceBusy`)
- **มินิเกมคุมไฟ (เวลาและไฟคำนวณฝั่ง server ทุก 0.25 วิ):**
  - ไฟเริ่ม 30, ลดเอง 4/วิ, แกว่งสุ่ม ±6/วิ
  - **เติมไฟ** = กด prompt ที่เตาซ้ำ หรือ `AlchemyAdjust("Stoke")` (+10) / **ลดไฟ** = `AlchemyAdjust("Cool")` (−10) กดถี่สุด 0.2 วิ
  - ต้องคุมไฟให้อยู่ในช่วงของสูตรรวม **6 วิ** ภายใน **12 วิ** (หารด้วยตัวคูณ Alchemy mastery)
- **ผล:**
  - **สำเร็จ:** ได้ยา, Alchemy EXP 25, `Counters.PillsBrewed`
  - **`Unstable`:** คุมไฟได้ไม่ถึงเวลา / **`Burnt`:** ไฟถึง 100 (ยาไหม้ทันที) — วัตถุดิบหายทั้งคู่ (`Counters.AlchemyFailed`)
  - **ยกเลิก (`AlchemyCancel`) / เดินห่างเตาเกิน 12 stud / ตาย / ออกจากเกม:** ล้มเหลว (`Cancelled`) วัตถุดิบหาย
  - **สำเร็จแต่กระเป๋าเต็ม:** ยาค้างที่เตา (`AlchemyUnclaimed`) กด prompt หรือ `AlchemyClaim` เพื่อรับ (หายถ้าออกจากเกม)
- **Passive สำนักเทพโอสถ (ALCHEMIST_SPIRIT):** ศิษย์สำนักใช้เวลาคุมไฟ ×0.8, โอกาส 25% ได้ยาเพิ่ม 1 เม็ด, ยาเพิ่ม EXP แรงขึ้น ×1.2 และได้ Contribution 5 ต่อการปรุงสำเร็จ
- **สำหรับ UI:** `AlchemyRecipe`, `AlchemyHeat`, `AlchemyHeatMin`, `AlchemyHeatMax`, `AlchemyProgress`, `AlchemyRequired`, `AlchemyTimeLeft`, `AlchemyResult` (เช่น `"Ok:QiGatheringPill:1"`, `"Fail:Burnt"`), `AlchemyUnclaimed`

### ใช้ยา (ผ่าน `LifeConsume` เดิม)
- `AlchemyService` ลงทะเบียนผลพิเศษกับ `LifeService:SetSpecialEffectHandler`
- **ยาที่ไม่มีผลตอนนี้ไม่เสียยา:** EXP เต็มขั้น 9 ได้ `ExpFull`, มีโบนัสทะลวงอยู่แล้วได้ `AlreadyActive`, ไม่ล้าและไม่บาดเจ็บได้ `NoEffect`
- **API ใหม่ที่ยาใช้:** `CultivationService:GrantPillExp`, `CultivationService:AddBreakthroughBonus`, `BodyService:GrantPillExp` (ไม่ติดเพดานต่อนาที), `BodyService:ClearOvertraining`, `RestService:ClearInjury`
- **โบนัสทะลวง:** ใช้ได้ครั้งเดียว หมดเมื่อทะลวง (สำเร็จหรือล้มเหลว) หรือครบเวลา ไม่เซฟข้ามการออกจากเกม; HUD อ่าน `BreakthroughBonus`

### ตีเหล็ก (Part ติด tag `Forge_Anvil`)
| แปลน | วัตถุดิบ | ได้ | รู้ตั้งแต่เริ่ม |
|---|---|---|---|
| `IronSword` | แร่เหล็ก 5, ฟืน 2 | กระบี่เหล็ก (โจมตี 5) | ✅ |
| `IronSpear` | แร่เหล็ก 4, หยกวิญญาณ 1, ฟืน 2 | ทวนเหล็ก (โจมตี 7) | ❌ เรียนจาก `Blueprint_IronSpear` |

- **ตีแบบจับเวลา:** กดค้าง **"ตีอาวุธ" 5 วิ** — server จับเวลาเองจาก `PromptButtonHoldBegan` ถึงตอนปล่อย/สำเร็จ ถ้าสั้นกว่า 4.7 วิได้ `TooFast`
- **เลือกแปลน:** Remote `ForgingSelect(blueprintId)` (ไม่เลือก = แปลนแรกที่รู้และมีวัตถุดิบ)
- **ใช้วัตถุดิบ:** ลบแร่/ฟืน + เพิ่มอาวุธใน `Update` เดียว ขาดได้ `Missing:<itemId>:<จำนวน>` กระเป๋าเต็มไม่เสียวัตถุดิบ
- **คุณภาพ (`Slot.Quality`):** 1 = ธรรมดา ×1.0, 2 = ดี ×1.15, 3 = ยอดเยี่ยม ×1.3
  - โอกาสตามเลเวล Blacksmithing: "ดี" 10% → 45%, "ยอดเยี่ยม" 1% → 20%
  - **คนที่ 3:** คูณ `Equip.PhysicalAtk` ด้วย `ForgingConfig.Qualities[Quality].StatMultiplier`
- **ไม่มีระบบความทนทาน (Durability) ใน prototype:** ไม่แสดงหลอดความทนทานปลอม
- **ตัวนับ:** `Counters.ItemsForged` / **สำหรับ UI:** `ForgeSelected`, `ForgeResult` (เช่น `"Ok:IronSword:2"`)

### เรียนสูตร/แปลน
- ไอเทมที่มี `Teaches` (`Recipe_BreakthroughPill`, `Blueprint_IronSpear`) ใช้ผ่าน Remote `RecipeLearn(itemId)`
- **ผล:** ลบไอเทม 1 ชิ้น และตั้ง `LearnedRecipes["Alchemy:BreakthroughPill"]` / `["Forge:IronSpear"]` = true
- **รู้อยู่แล้ว:** ได้ `AlreadyKnown` และไม่เสียไอเทม
- **ที่มาของตำรา/แปลน:** หีบสมบัติ (Issue ถัดไป)

### ฟืน
- Part ติด tag `Gather_Firewood` ได้ฟืน 1–3 ท่อน เกิดใหม่ 40 วิ และได้ Body EXP 1
- **ตัวนับ:** `Counters.WoodGathered`

## 19. หีบสมบัติ — Issue #30

**ไฟล์:** `Config/TreasureConfig.luau`, `Util/TreasureMath.luau`, `Services/TreasureService.luau`
**ตัวเลข:** ตารางของ น้ำหนัก เวลา และคูลดาวน์ เป็นค่า `[เสนอ]` ใน `TreasureConfig`

### วางหีบ (คนที่ 4)
- **Tag ตามระดับ:** วาง Part แล้วติด tag `Treasure_Common` / `Treasure_Rare` / `Treasure_Ancient` server สร้าง ProximityPrompt **"เปิดหีบ"** (กดค้าง) ให้เอง
- **ChestId:** ใส่ attribute `ChestId` (ตัวอักษร/ตัวเลข/`_` ไม่ซ้ำกัน) ให้ทุกหีบ ใช้เป็นคีย์คูลดาวน์
  - ถ้าไม่ใส่ ระบบใช้ชื่อ Part แทน หีบที่ชื่อซ้ำกันจะใช้คูลดาวน์ร่วมกัน
- **ตำแหน่ง:** หีบหายากควรวางในพื้นที่เสี่ยง และ**หีบโบราณต้องอยู่ในเขต `ForbiddenLand`** ไม่งั้นได้ `NotInRiskZone`

### ระดับหีบ
| ระดับ | กดค้าง | คูลดาวน์ต่อคน | สุ่มกี่อย่าง | ของที่อาจได้ |
|---|---|---|---|---|
| ธรรมดา | 1 วิ | 5 นาที | 2 | หญ้าวิญญาณ, โสมแดง, แร่เหล็ก, ฟืน, ตำลึงทอง 20–60, โอสถรักษา |
| หายาก | 2 วิ | 15 นาที | 2 | บัวหยก, หยกวิญญาณ, โอสถรวมปราณ, โอสถหลอมกายา, ตำลึงทอง 100–250, **แปลนทวนเหล็ก**, **ตำรายาทะลวงขั้น** |
| โบราณ | 4 วิ | 60 นาที | 3 | กล้วยไม้จันทรา, เห็ดหลินจือโลหิต, เหล็กดารา, โอสถทะลวงขั้น, หินวิญญาณ 1–2, ตำรายาทะลวงขั้น, แปลนทวนเหล็ก |

- **สุ่มของ:** สุ่มฝั่ง server ตามน้ำหนัก ในหีบเดียวกันไม่ได้ของซ้ำรายการ
- **ของหายาก (แปลน/ตำรา):** เป็นทางลัด ไม่ใช่ทางเดียวที่จะไปต่อในเกม เพราะกระบี่และยา 4 สูตรรู้ตั้งแต่เริ่ม

### กติกา
- **นโยบายการเปิด:** แต่ละคนเปิดหีบเดียวกันได้ของตัวเอง แล้วรอคูลดาวน์ต่อคน
  - เวลาเปิดล่าสุดเก็บใน `Counters["Chest_<ChestId>"]` ไม่หายเมื่อออกจากเกม
- **กันได้ของซ้ำ:** ตรวจคูลดาวน์ ให้ของ/เงิน และบันทึกเวลา ใน `Update` เดียว เปิดซ้อนพร้อมกันจึงได้ของครั้งเดียว
- **กระเป๋าใส่ของได้ไม่ครบ:** ได้ `InventoryFull` ไม่ได้ของเลย และ**ไม่เสียคูลดาวน์**
- **ผลที่ไม่สำเร็จอื่น ๆ:** `TooFar` (ยืนห่างเกิน 10 stud), `Cooldown:<วินาทีที่เหลือ>`
- **ตัวนับ:** `Counters.ChestsOpened`
- **สำหรับ UI:** `ChestResult` เช่น `"Ok:SpiritGrass:3,GoldTael:40"` / `"Fail:Cooldown:245"`
  - `TreasureService:GetCooldownLeft(player, part)` ใช้แสดงเวลาที่เหลือ
- **ระบบอื่น:** ฟัง Signal `TreasureService.Opened(player, tierId, rewards)`

**ยังไม่มีในงานนี้:**
- **ตำราวิชาต่อสู้ (Manual):** รอระบบวิชาของคนที่ 3 แล้วเพิ่มลงตารางของในหีบที่ config
- **โมเดลหีบ/ฉาก:** คนที่ 4
- **UI:** คนที่ 5

## 20. ล่าสัตว์ (ไก่ป่า / กระต่ายป่า) — Issue #32

**ไฟล์:** `Config/HuntingConfig.luau`, `Services/HuntingService.luau`
**ตัวเลข:** HP ความเร็ว ระยะหนี จำนวน และเวลา เป็นค่า `[เสนอ]` ใน `HuntingConfig`

### เขตเกิด (คนที่ 4)
- **วาง Part เป็นเขตเกิด** แล้วติด tag `Hunt_Chicken` / `Hunt_Rabbit`
  - ตั้ง Part เป็นโปร่งใสและไม่ชนได้
  - **ควรสูงพอครอบพื้น** (เช่น 20 stud) เพราะเขตคิดเป็นกล่อง 3 มิติ
- **ใส่ attribute `MaxCount`** เพื่อกำหนดจำนวนสัตว์สูงสุดในเขตนั้น (ค่าเริ่มต้น ไก่ 4 / กระต่าย 3)
- **ตัวสัตว์สร้างจาก Part พื้นฐาน** ไว้ในโฟลเดอร์ `workspace.Creatures` (ไม่ใช้ asset ภายนอก) คนที่ 4 เปลี่ยนเป็นโมเดลสวยได้ทีหลัง

| ชนิด | HP | เดิน / หนี | หนีเมื่อผู้เล่นใกล้ | เนื้อดิบ | เกิดใหม่ |
|---|---|---|---|---|---|
| ไก่ป่า | 20 | 6 / 12 | 14 stud | 1 | 30 วิ |
| กระต่ายป่า | 30 | 7 / 18 | 18 stud | 1–2 | 45 วิ |

### การเกิดและ AI (server ควบคุมทั้งหมด)
- **ตัวควบคุมการเกิด:** ตรวจทุก 2 วิ เติมสัตว์ทีละ 1 ตัวต่อเขต จนครบ `MaxCount`
  - สัตว์ตายหรือถูกจับแล้ว เขตนั้นรอเวลาเกิดใหม่ก่อนเติม
  - **เพดานรวมทั้งเซิร์ฟเวอร์ 40 ตัว**
- **AI (ทุก 0.3 วิ):** ยืนนิ่ง 2–5 วิ → เดินเล่นไปจุดสุ่มในเขต → **หนี**เมื่อผู้เล่นเข้าใกล้ (เร็วขึ้น และไม่ออกนอกเขต) → ออกนอกเขตแล้วกลับเข้าเขต
  - วนตรวจเฉพาะสัตว์ที่มีอยู่ ไม่สแกนทั้งโลก
- **Network owner:** server เป็นเจ้าของการเคลื่อนที่ client ขยับสัตว์เองไม่ได้

### ได้เนื้อ 2 ทาง
1. **จับ (ใช้ได้ตอนนี้):** กดค้าง **"จับไก่ป่า / จับกระต่ายป่า"** ที่ตัวสัตว์ (1 / 1.5 วิ ภายใน 7 stud)
   - สัตว์หนี ต้องไล่ให้ทันหรือต้อนจนมุม ส่วนกระต่ายต้องวิ่งเร็ว
   - ได้เนื้อเข้ากระเป๋าทันที **กระเป๋าเต็ม = จับไม่ได้ สัตว์ไม่หาย**
   - ปิดการจับได้ที่ `AllowCatch` ของแต่ละชนิด
2. **ฆ่า (ระบบต่อสู้ของคนที่ 3):** `HuntingService:DamageCreature(player, creatureModel, amount)`
   - **HP อยู่ฝั่ง server** ตรวจว่าคนตียืนห่างไม่เกิน 25 stud และดาเมจต่อครั้งไม่เกิน 500 โดนตีแล้วสัตว์หนี
   - **ตาย → เป็นซาก** มี prompt **"เก็บเนื้อ"** 20 วิแรกเก็บได้เฉพาะคนที่ทำดาเมจมากสุด (`NotOwner`) และซากหายใน 60 วิ
   - กระเป๋าเต็มตอนเก็บ ซากยังอยู่
   - `HuntingService:IsCreature(model)` / `GetCreatureInfo(model)` ให้ระบบต่อสู้ตรวจเป้า
   - ถ้ามีอะไรทำ Humanoid ของสัตว์ตายเอง จะเป็นซากที่ไม่มีเจ้าของ
- **ทั้งสองทางได้:** Hunting mastery 12, `Counters.CreaturesHunted` และโบนัส Mastery (โอกาสได้เนื้อเพิ่ม 1)
- **Signal:** `Hunted(player, speciesId, "Catch" | "Kill", meat)`, `Killed(speciesId, owner?)`
- **สำหรับ UI:**
  - `HuntResult` บน Player เช่น `"Ok:2"` / `"Fail:InventoryFull"`
  - attribute บนตัวสัตว์: `CreatureSpecies`, `HP`, `MaxHP`, `Dead`, `OwnerUserId`
- **ทดสอบ:** `SetSpawningEnabled(false)`, `SpawnCreature(speciesId, position, area?)`, `DespawnAll()`

**ยังไม่มีในงานนี้:**
- **ระบบโจมตีจริง สัตว์อสูรที่ไล่โจมตีผู้เล่น และบอส:** คนที่ 3
- **โมเดล/อนิเมชันสัตว์:** คนที่ 4
- **UI:** คนที่ 5

## 21. หน้าต่างคุยกับ NPC ของระบบคนที่ 1 — Issue #34

**ไฟล์:** `src/client/Controllers/NpcInteractionController.luau` (ฝั่ง client อย่างเดียว ไม่แก้ server)

### การทำงาน
- **ปุ่มพูดคุย:** client สร้าง ProximityPrompt **"พูดคุย"** (กด E ภายใน 6 stud — สั้นกว่าระยะห่างของ NPC ที่ยืนเรียงกัน) ที่ทุกจุดที่ติด tag `Shop_*`, `CurrencyExchangePoint`, `BlackMarket`, `Sect_*`
  - ถ้า tag ติดที่ Model จะใช้ `PrimaryPart`
  - รองรับ StreamingEnabled: ตรวจซ้ำทุก 2 วิ เพราะ Model มาถึงก่อนชิ้นส่วน และชิ้นส่วนถูกสร้างใหม่เมื่อ stream กลับเข้ามา
- **การเปิด/ปิดหน้าต่าง:** กดแล้วเปิดหน้าต่างตามชนิด NPC และปิดเองเมื่อเดินห่างเกิน 14 stud หรือกดปุ่ม ✕
- **อัปเดตอัตโนมัติ:** หน้าต่างรีเฟรชเองเมื่อ `Currency` / `Inventory` / `Talent` / `Sect` เปลี่ยน (ผ่าน `DataController`)
- **กันกดซ้ำ:** ระหว่างรอคำตอบจาก server ปุ่มอื่นจะยังไม่ส่งคำขอ
- **ผลลัพธ์:** แสดงเป็นภาษาไทยที่แถบล่าง

| NPC | สิ่งที่ทำได้ | Remote |
|---|---|---|
| ร้านค้า | ดูราคา, ซื้อ 1 / 5 (ของชิ้นเดียวซื้อทีละ 1) | `ShopBuy` |
| จุดแลกเงิน | ใส่จำนวนชุด แลก ทอง ⇄ หินวิญญาณ ⇄ หินวิญญาณระดับสูง | `CurrencyExchange` |
| ตลาดมืด | ดูระดับคุณสมบัติ 4 สาย และราคาขั้นถัดไป แล้วอัปเกรด | `BlackMarketUpgradeTalent` |
| NPC สำนัก | **ยังไม่มีสำนัก:** ดูเกณฑ์และค่าสมัคร แล้วกดสมัคร | `SectJoin` |
| | **ศิษย์สำนักนี้:** เลื่อนยศ, รับเบี้ยเลี้ยง, บริจาคของ | `SectRequestPromotion`, `SectClaimStipend`, `SectDonate` |
| | **ออกจากสำนัก:** ต้องกด "ยืนยัน" ภายใน 5 วิ | `SectLeave` |
| | **ศิษย์สำนักอื่น:** แจ้งว่าต้องออกจากสำนักเดิมก่อน | — |

- **API ให้ระบบอื่นฝั่ง client:** `NpcInteractionController:Open(kind, arg, title, anchor)` / `Close()` / `IsOpen()`
- **สำหรับคนที่ 5:** หน้าตาเป็นแบบพื้นฐาน เปลี่ยนหน้าตาได้เลยโดยใช้ Remote เดิม เพราะ server ตรวจทุกอย่างอยู่แล้ว

### ปุ่มเมนูบน HUD — Issue #36
- **ทีมตกลงแล้ว:** หน้าต่างร้านค้า / ตลาดมืด / หลอมยา-คราฟต์ **เปิดด้วยการเดินไปกด E ที่ NPC หรือเตาเท่านั้น** ไม่ได้เปิดจากเมนูข้างจอ
- **`src/client/Controllers/HudMenuController.luau`:** ตอนเข้าเกมจะซ่อนปุ่ม `Shop`, `Black`, `Craft` ใน `ImmortalHUD.HUD.Menu` แล้วเลื่อนปุ่มที่เหลือให้ชิดกัน
  - ถ้า HUD ไม่มีปุ่ม 3 ปุ่มนี้อยู่แล้ว (HUD เวอร์ชันใหม่) จะไม่ขยับปุ่มอะไรเลย
  - ไม่แก้สคริปต์ HUD ใน Studio และถ้าไม่มี `ImmortalHUD` จะไม่ทำอะไร
- **สำหรับคนที่ 5:** ถ้าทำ HUD ใหม่ ไม่ต้องใส่ปุ่ม 3 ปุ่มนี้ (หรือตั้งชื่อปุ่มตามเดิม controller จะซ่อนให้เอง)

### UI Karma ฝั่ง client — Issue #39
**ไฟล์:** `src/client/Controllers/KarmaUiController.luau` อ่าน attribute บน Player อย่างเดียว

**เป็นตัวสำรองของ ImmortalHUD (คนที่ 5):**
- **มี ImmortalHUD:** ถ้า HUD มีสคริปต์ `Nameplates` / `HudData` / `ZoneBanner` ส่วนที่ตรงกันของไฟล์นี้จะ**ปิดตัวเอง** ไม่แสดงซ้ำ (รอ HUD 5 วิ และถ้า HUD มาทีหลังก็ปิดส่วนที่ซ้ำให้)
- **ไม่มี ImmortalHUD:** หรือเป็น HUD รุ่นที่ยังไม่มีส่วนนั้น ไฟล์นี้แสดงแทนด้วยหน้าตาเดียวกับ HUD
  - ใช้สีหมึกและทองชุดเดียวกัน (`F1E8D2` / `E8584A` / `E0C78E`) และฟอนต์ BuilderSans
  - ข้อความและสีเขตตรงกับ ZoneBanner

| ส่วน | แทนสคริปต์ใน HUD | หน้าตา | attribute ที่ใช้ |
|---|---|---|---|
| ป้ายชื่อเหนือหัวผู้เล่นคนอื่น | `Nameplates` | ชื่อ (สีแดงเมื่อชื่อแดง) + "ยศ · สำนัก" ขนาดตาม stud ระยะ 90 ซ่อนชื่อเดิมของ Roblox | `RedName` (#14), `SectId` / `SectRank` (#37) |
| Karma / ค่าหัว (มุมขวาบน) | `HudData` | "กรรม -42 · ค่าหัว 15" + ป้าย "ชื่อแดง" ซ่อนเมื่อเป็น 0 | `Karma`, `Bounty`, `RedName` |
| ป้ายบอกเขต (กลางบน) | `ZoneBanner` | จุดสี + ข้อความ + ขอบสีตามเขต | `CurrentZone` (#37) |

- **ก่อน #37 merge:** บรรทัด "ยศ · สำนัก" และป้ายเขตจะซ่อนไว้ แล้วขึ้นเองเมื่อ server ตั้ง attribute ให้
- **ป้ายเหนือหัวตัวเอง:** ไม่แสดง (ตั้ง `KarmaUiController.NameTagShowSelf = true` ได้ตอนทดสอบคนเดียว)

### HudData ผ่าน Rojo — Issue #41
**ไฟล์:** `src/gui/ImmortalHUD/HudData.client.luau` → `StarterGui.ImmortalHUD.HudData` (LocalScript)

- **Rojo ดูแลแค่สคริปต์นี้:** `default.project.json` ตั้ง `$ignoreUnknownInstances` ไว้ที่ `StarterGui` และ `ImmortalHUD` ส่วนอื่นของ HUD (Frame, สคริปต์อื่น, DeathScreen) ยังทำใน Studio และ Rojo ไม่ลบหรือแก้
- **แก้ HudData ที่ repo เท่านั้น:** ถ้าแก้ใน Studio Rojo จะเขียนทับตอน sync
- **แถว "กรรม" แสดงตลอด** แม้เป็น 0 (0 สีปกติ, บวกสีหยก, ลบสีแดง) แถว "ค่าหัว" ซ่อนเมื่อเป็น 0 ป้าย "ชื่อแดง" แสดงเมื่อ `RedName`
- **place ที่ไม่มีหน้าตา HUD:** Rojo สร้าง `ImmortalHUD` เปล่าที่มีแค่ HudData สคริปต์จะ warn แล้วหยุด (ไม่ค้างรอ) และ `KarmaUiController` จะถือว่า HUD มีส่วน Karma แล้ว จึงไม่แสดงกล่องสำรอง
- **แก้ `default.project.json` แล้วต้องรีสตาร์ท `rojo serve`** และกด Connect ใหม่ ถึงจะ sync mapping ใหม่

### ท่าของระบบคนที่ 2 (ฝั่ง client) — Issue #45
**ไฟล์:** `src/shared/Config/ActivityAnimationConfig.luau` (ตาราง Animation ID) และ `src/client/Controllers/ActivityAnimationController.luau`

- **ท่า:** R15 สร้างด้วย AI ของ Roblox Studio อัปโหลดในกลุ่มเจ้าของเกม จึงเล่นได้ในเกมจริง
  - **เปลี่ยนท่า:** ใส่ ID ใหม่ใน config ได้ (ต้องเป็นของกลุ่มเจ้าของเกม) ใส่ `""` = ไม่เล่นท่านั้น
- **ท่าค้างตามสถานะ** (เรียงตามความสำคัญ, priority `Action`):

| ท่า | เล่นเมื่อ |
|---|---|
| `Rest` นอนพัก | `Resting = true` |
| `Carry` แบกหิน / แบกลัง | `CarryingRock = true` หรือ `JobKind = "Delivery"` |
| `Waterfall` ยืนใต้น้ำตก | `WaterfallTraining = true` |
| `Fishing` ตกปลา | `FishingState` มีค่า |

- **ท่าตอนกด E** (priority `Action2` ทับท่าค้าง) อ่านจากชื่อ ProximityPrompt ที่ server สร้าง:

| Prompt | ท่า |
|---|---|
| `BodyTrainingPrompt` ที่ `Body_PunchPost` / `Body_LiftWeights` | `Punch` (ครั้งเดียว 1.5 วิ เริ่มที่ช่วงชกของคลิป) / `LiftWeights` |
| `GatherPrompt` ตามชนิดจุด Herb / Ore / Wood | `Gather` / `Mine` / `Chop` |
| `CookPrompt` / `ForgePrompt` / `CatchPrompt` | `Cook` / `Forge` / `Gather` |
| `AlchemyPrompt` | `Alchemy` (ครั้งเดียว 2.5 วิ) |

- **ท่าครั้งเดียว** ตั้ง `StartSeconds` ให้เริ่มกลางคลิปได้ (ข้ามช่วงยืนเฉยต้นคลิป) และ `Speed` ปรับความเร็ว (#53)
- **หันเข้าหาจุด:** กด E แล้วตัวละครหันหน้าเข้าหาจุดก่อนเล่นท่า ถ้าตั้ง `StandDistance` จะขยับไปยืนห่างกลางจุดเท่านั้นด้วย (ชกเสา = 3 stud ให้หมัดถึงเสา) (#53)
- **ท่าอยู่กับที่:** ระหว่างตัวละครเล่นท่าในตารางนี้ client ตัดการเลื่อนแนวนอนของ joint `Root` ทุกเฟรม (`PreSimulation`) ท่าจาก AI ที่ก้าวเท้าจึงไม่เดินเอง แต่ยังบิดตัว/ย่อตัวได้ ทำกับตัวละครทุกคนในเครื่อง ผู้เล่นอื่นจึงเห็นอยู่กับที่ด้วย (รองรับ joint ทั้ง `Motor6D` และ `AnimationConstraint`) (#53)
- กดค้าง = เล่นระหว่างค้าง หยุดเมื่อปล่อย, ทำเสร็จ หรือเดินออก (เร็วเกิน 3 stud/วิ)
- **ไม่รวม** ท่ากระบี่ / ต่อสู้ / นั่งสมาธิ (Issue #8)

## 22. การทดสอบ

**ตรวจได้โดยไม่ต้องเปิด Studio**
- `rojo build default.project.json -o <ไฟล์ทดสอบ>.rbxlx`
- ตรวจ type ด้วย luau-lsp

**ต้องทดสอบใน Studio (ยังไม่ได้ทดสอบ: ตอนนี้ยังไม่ sync เข้า Studio)**
1. **เข้าเกมครั้งแรก:** Output ต้องขึ้น `ใช้ storage: Mock` และ `DataController:Get("Currency").GoldTael == 100`
2. **`Update` สำเร็จ:** ฝั่ง client ได้ `Changed` ที่มีค่าใหม่
3. **ยกเลิกการแก้:** `Update` ที่คืน false หรือ error ต้องไม่ทำให้ข้อมูลเปลี่ยน
4. **mutator yield:** ใช้ `task.wait` ใน mutator ต้องได้ `Yielded` และข้อมูลไม่เปลี่ยน
5. **transactionId ซ้ำ:** ส่งรหัสเดิมรอบที่สองต้องได้ `Duplicate`
6. **retry ตอนโหลด:** `SetAdapterForTesting(MockAdapter.new({ FailLoads = 2 }))` ต้องโหลดสำเร็จหลัง retry
7. **โหลดล้มเหลวทั้งหมด:** `FailLoads = 99` ต้องถูก kick และไม่มีข้อมูลเปล่าเซฟทับ
8. **lock ชนกัน:** ใช้ `SetRecord` ใส่ lock ของ session อื่นที่ยังไม่หมดอายุ ต้องรอแล้วถูก kick ด้วยข้อความ lock
9. **เซฟข้ามการเข้าเกม:** ใช้ DataStore ทดสอบจริง (`UseRealDataStoreInStudio = true`) เพราะ Mock พิสูจน์ไม่ได้
