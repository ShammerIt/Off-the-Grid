// Food-only subset of ACDevkit/Kerosene src/wallet.cpp, MIT.
// See LICENSE-Kerosene.txt. Includes their build checks and item transaction.
// No balance changes, code patches or payment functions are compiled.
namespace wallet {
namespace {
constexpr uint32_t kImageSize = 0x0B06D000u;
constexpr uint32_t kMoneyItem = 0x7C407083u;      // joaat("currency_cash"): the item's type
constexpr uint32_t kBucketHash[3] = {0x96F2DE61u, 0x545AA73Au, 0xA1768710u};  // wallet, bank, stash (VISE's PATHSET_PLAYER_CURRENCY[_BANK|_STASH])
constexpr uint64_t kQtyOff = 0x18, kDefOff = 0x38, kDefHashOff = 0x08;  // item: int64 quantity, -> definition, whose +8 is the type
constexpr uint64_t kInfoRva = 0x0AB56E38;         // the local player's physical entity; +0x9C is its ped handle
constexpr uint64_t kPedHandleOff = 0x9C;
constexpr uint64_t kEntityFromHandleRva = 0x050AB0D0;  // entity* (uint32 handle)
constexpr uint64_t kBankRva = 0x00B7C910, kStashRva = 0x00B7C990, kCashRva = 0x00B7C9E0, kTotalRva = 0x00B7CA30;  // int64 ()
constexpr uint64_t kReadyRva = 0x00129270;        // uint32 (uint32 ped[+0x0C], uint64 ped[+0x10]): the inventory is usable
constexpr uint64_t kCurrencyDefRva = 0x03338D40;  // void* (uint32 currency hash)
constexpr uint64_t kForEachRva = 0x02EB7360;      // void (ped, currency definition, callback*)
constexpr uint64_t kItemLookupRva = 0x02EB6CA0;   // item* (items, uint16 count, uint32 type, uint32 variant)
constexpr uint64_t kCopy16Rva = 0x008D04C0, kNoopRva = 0x00004380;  // the game's in-place callback copy / destroy
constexpr uint64_t kHudRva = 0x00B7CA60;          // void (int64 total, cash, stash, bank): the HUD's "wallet updated"
constexpr int64_t kMaxCash = 2000000000LL;        // clear of any 32-bit arithmetic on the HUD side

struct Sig { uint32_t rva; uint8_t b[12]; };
const Sig kSigs[] = {
    {uint32_t(kHudRva), {0x48, 0x83, 0xEC, 0x48, 0x48, 0x8D, 0x44, 0x24, 0x40, 0x4C, 0x8D, 0x5C}},
    {uint32_t(kBankRva), {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x1D, 0xA5, 0xFD, 0x09, 0x48}},
    {uint32_t(kStashRva), {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x9D, 0xA4, 0xFD, 0x09, 0x48}},
    {uint32_t(kCashRva), {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x4D, 0xA4, 0xFD, 0x09, 0x48}},
    {uint32_t(kTotalRva), {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0xFD, 0xA3, 0xFD, 0x09, 0x48}},
    {uint32_t(kReadyRva), {0x48, 0x89, 0xD0, 0x48, 0x85, 0xD2, 0x74, 0x0A, 0x89, 0xCA, 0x48, 0x89}},
    {uint32_t(kCurrencyDefRva), {0x56, 0x48, 0x8B, 0x05, 0x58, 0xE8, 0x87, 0x07, 0x48, 0x85, 0xC0, 0x74}},
    {uint32_t(kForEachRva), {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0xF8, 0x00, 0x00, 0x00}},
    {uint32_t(kItemLookupRva), {0x56, 0x57, 0x66, 0x85, 0xD2, 0x74, 0x6D, 0x0F, 0xB7, 0xD2, 0xC1, 0xE2}},
    {uint32_t(kCopy16Rva), {0x48, 0x85, 0xC9, 0x74, 0x08, 0xC5, 0xF8, 0x10, 0x02, 0xC5, 0xF8, 0x11}},
    {uint32_t(kNoopRva), {0xC3, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC}},
    {uint32_t(kEntityFromHandleRva), {0x48, 0x83, 0xEC, 0x28, 0xE8, 0x17, 0x00, 0x00, 0x00, 0x48, 0x85, 0xC0}},
};

// ---- Paying a character (0.10.1): its own inventory, credited by the game's own transaction call. The method (pay an
// inventory through its transaction query; the game creates the cash item when there is none) is worldsmith's (worldsmithh
// and the worldsmith contributors, GPL-3.0-or-later), and woxa99 (pull request #20) found these addresses in 1.0.2.1; the
// code is Kerosene's own. Checked separately from the wallet above: off on its own if any of these bytes differ.
constexpr uint64_t kPedEntityRva = 0x0526E340;      // entity* (const 16-byte ped reference*)
constexpr uint64_t kInventoryCashRva = 0x00B7CA10;  // int64 (inventory*): the cash it holds, 0 without a cash item
constexpr uint64_t kPayRva = 0x011FC930;            // void (query*, uint32* transaction, uint32 item, int64 amount, uint32 reason, const uint8* flags)
constexpr uint64_t kNoTransactionRva = 0x0AB3CD80;  // uint32: the transaction id the game uses for "none"
constexpr uint64_t kQueryOff = 0x198;               // inventory -> its transaction query
constexpr uint32_t kPayReason = 0xBC9403C8u;        // the reason the game files a cash credit under
const Sig kPaySigs[] = {
    {uint32_t(kPedEntityRva), {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x86, 0x8F, 0x1C, 0xFB, 0x48, 0x85}},
    {uint32_t(kInventoryCashRva), {0x48, 0x85, 0xC9, 0x74, 0x10, 0xBA, 0x83, 0x70, 0x40, 0x7C, 0x41, 0xB8}},
    {uint32_t(kPayRva), {0x4D, 0x85, 0xC9, 0x0F, 0x8F, 0xA7, 0x7E, 0xCC, 0x01, 0x8B, 0x05, 0x41}},
};
using PedEntityFn = uint64_t(__fastcall*)(const Ped* ref);
using InventoryCashFn = int64_t(__fastcall*)(uint64_t inventory);
using PayFn = void(__fastcall*)(uint64_t query, uint32_t* transaction, uint32_t item, int64_t amount, uint32_t reason, const uint8_t* flags);

// ---- BuckMe: the same transaction with the bank's slots (0.12.0, issue #53). kPayRva always fills the wallet's, so these are
// the steps it takes itself (0x02EC47E0), with the bank's currency definition given to the slot search, so the game books the
// money as a deposit: it can be spent, withdrawn and moved to family savings. Writing the account's number instead (what Add
// BuckMe did up to 0.11.1) only changes what the game shows: while that and the real balance differ, the game refuses every
// bank transaction until a reload (Kerosene-VN's notes, 2026-12-09), and since the account limit rose with the story the
// number didn't even show (#53). From realKarasu's pull request #98, with the call details of Storm's #125 (the new
// transaction's fourth argument, a zeroed change buffer, the slot list checked). Checked separately, like the block above.
constexpr uint64_t kNewTransactionRva = 0x02EC2410;  // tx* (query*, uint32 reason, uint8 flags)
constexpr uint64_t kFindSlotsRva = 0x008F8C70;       // uint8 (query*, uint32 item, int64 amount, SlotList*, definition*, null): each slot and what fits in it
constexpr uint64_t kMakeChangeRva = 0x02EBA520;      // void (out change, uint32 item, int64 amount, slot*, uint32 slot id, uint8, uint32 reason, const uint8 id[16], uint64, uint8)
constexpr uint64_t kAddChangeRva = 0x015A4F20;       // void (tx*, change*, uint8 flags)
constexpr uint64_t kFreeChangeRva = 0x00BFE920;      // void (change*)
constexpr uint64_t kCommitRva = 0x00DAABA0;          // void (query*, uint32* transaction, tx**): the game owns the tx from here
constexpr uint64_t kFreeRva = 0x04D9C130;            // void (void*)
constexpr uint64_t kNoItemIdRva = 0x0ABB6900;        // 16 bytes: the instance id the game uses for "a new one"
constexpr uint64_t kTxChangesOff = 0x16C;            // tx -> uint32 how many changes it holds
const Sig kBankPaySigs[] = {
    {uint32_t(kNewTransactionRva), {0x48, 0x83, 0xEC, 0x28, 0x89, 0xD0, 0x48, 0x8D, 0x54, 0x24, 0x27, 0x44}},
    {uint32_t(kFindSlotsRva), {0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81}},
    {uint32_t(kMakeChangeRva), {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0x48}},
    {uint32_t(kAddChangeRva), {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0x18, 0x02, 0x00, 0x00}},
    {uint32_t(kFreeChangeRva), {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48}},
    {uint32_t(kCommitRva), {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xD6, 0x49, 0x8B}},
    {uint32_t(kFreeRva), {0xE9, 0x1B, 0x00, 0x00, 0x00, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC}},
};
constexpr uint32_t kSlotSize = 0x38;
// The list the slot search fills: it starts on its own four slots and moves to the game's heap when there are more.
struct alignas(16) SlotList {
    uint32_t capacity, count;
    uint8_t* data;
    uint8_t own[4 * kSlotSize];
};
static_assert(offsetof(SlotList, data) == 0x08 && offsetof(SlotList, own) == 0x10, "slot list layout");
using NewTransactionFn = uint64_t(__fastcall*)(uint64_t query, uint32_t reason, uint8_t flags, uint32_t zero);  // #125: r9 is passed (0)
using FindSlotsFn = uint8_t(__fastcall*)(uint64_t query, uint32_t item, int64_t amount, SlotList* out, void* definition, void* snapshot);
using MakeChangeFn = void(__fastcall*)(void* change, uint32_t item, int64_t amount, const uint8_t* slot, uint32_t slotId, uint8_t, uint32_t reason,
                                       const uint8_t* id, uint64_t, uint8_t);
using AddChangeFn = void(__fastcall*)(uint64_t tx, void* change, uint8_t flags);
using FreeChangeFn = void(__fastcall*)(void* change);
using CommitFn = void(__fastcall*)(uint64_t query, uint32_t* transaction, uint64_t* tx);
using FreeFn = void(__fastcall*)(void* p);
using DeleteTransactionFn = void(__fastcall*)(uint64_t tx, uint32_t freeIt);

// A character's own inventory, as the game files it.
struct Purse {
    uint64_t inventory = 0, storage = 0, query = 0;
    uint32_t id = 0;
    bool same(const Purse& o) const { return inventory == o.inventory || (query && query == o.query) || (id == o.id && storage == o.storage); }
};
using ReadyFn = uint32_t(__fastcall*)(uint32_t id, uint64_t storage);
using EntityFn = uint64_t(__fastcall*)(uint32_t handle);
uint64_t g_base = 0;
int g_state = 0;  // 0 not checked, 1 usable, -1 not usable
bool g_faulted = false;
std::string g_why;

bool readable(uint64_t p, size_t n) {
    if (p < 0x10000 || p + n < p) return false;
    MEMORY_BASIC_INFORMATION mi;
    for (uint64_t q = p & ~0xFFFull; q < p + n; q += 0x1000)
        if (!VirtualQuery(reinterpret_cast<void*>(q), &mi, sizeof(mi)) || mi.State != MEM_COMMIT ||
            (mi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) || !(mi.Protect & 0xEE))
            return false;
    return true;
}
bool peek(uint64_t p, void* out, size_t n) {
    if (!readable(p, n)) return false;
    memcpy(out, reinterpret_cast<const void*>(p), n);
    return true;
}

// Is this the build the addresses are for, and does every function start with the bytes recorded for it?
bool check() {
    if (g_state) return g_state > 0;
    g_state = -1;
    g_base = reinterpret_cast<uint64_t>(getGameBase());
    uint32_t pe = 0, stamp = 0, size = 0;
    if (!g_base || !peek(g_base + 0x3C, &pe, 4) || pe < 0x40 || pe > 0x1000 || !peek(g_base + pe + 8, &stamp, 4) ||
        !peek(g_base + pe + 0x18 + 0x38, &size, 4)) {
        g_why = "the game image can't be read";
        return false;
    }
    if (stamp != KEROSENE_GAME_BUILD || size != kImageSize) {
        g_why = util::fmt("needs game build 1.0.2.1 (this one is %08X)", stamp);
        return false;
    }
    for (const Sig& s : kSigs) {
        uint8_t now[12] = {};
        if (!peek(g_base + s.rva, now, 12) || memcmp(now, s.b, 12) != 0) {
            g_why = util::fmt("the game's code at %08X isn't the expected one", s.rva);
            util::log("wallet: locked: the bytes at RVA %08X don't match", s.rva);
            return false;
        }
    }
    g_state = 1;
    util::log("wallet: bound (image %llX)", static_cast<unsigned long long>(g_base));
    return true;
}

// ---- guarded calls into the game. No C++ objects live in these functions (SEH rules). ---------------------
bool guardedPurse(const Ped& who, Purse* out) {
    *out = Purse{};
    alignas(16) const Ped ref = who;
    __try {
        const uint64_t entity = reinterpret_cast<PedEntityFn>(g_base + kPedEntityRva)(&ref);
        if (!entity) return true;  // no entity: no purse (not a fault)
        const uint32_t handle = *reinterpret_cast<const uint32_t*>(entity + kPedHandleOff);
        if (!handle) return true;
        const uint64_t inv = reinterpret_cast<EntityFn>(g_base + kEntityFromHandleRva)(handle);
        if (!inv) return true;
        out->inventory = inv;
        out->id = *reinterpret_cast<const uint32_t*>(inv + 0x0C);
        out->storage = *reinterpret_cast<const uint64_t*>(inv + 0x10);
        out->query = *reinterpret_cast<const uint64_t*>(inv + kQueryOff);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        *out = Purse{};
        return false;

    }
}
bool transactionSupported() {
    if(!check()) return false;
    auto matches=[](const Sig& s) {
        uint8_t bytes[12]{};
        return peek(g_base+s.rva,bytes,sizeof(bytes)) && !memcmp(bytes,s.b,sizeof(bytes));
    };
    if(!matches(kPaySigs[0]))return false;
    for(const auto& s:kBankPaySigs)if(!matches(s))return false;
    return true;
}
} // anonymous namespace

// ---- Items through the game's own transaction builder ----------------------------------------------------------------
// From ReSerendipity's pull request #223 (Add All to Wardrobe), as Gamen0ut's #236 (Fill Consumables) carries it,
// unchanged; 0.13.0's Item Spawner gives through it too. Whichever lands first, the other drops its copy.
// A shop purchase is a transaction: research/cash/NOTES.md traced one debiting the wallet and adding a worn wardrobe
// piece through the transaction natives. 0.12.0 already builds a transaction for BuckMe (guardedBankPay); this is that
// builder with the items as its changes and no cash change, so pieces come in the way the game books a purchase instead
// of through VI_GIVE_ITEM_TO_PED_ASYNC, which the game answers "status 5" and then drops (100 pieces over 50 tops and 35
// categories, 2026-12-15: none kept, the inventory tree unchanged). One transaction holds the whole batch, committed
// once: 25 pieces in one commit, so a bad batch costs 25, not 6,000.
// 0 committed, 1 inventory not ready, 2 no transaction, 3 nothing to commit, 4 fault; -1/-2 not usable / no query.
int addItems(const Ped& who, const uint32_t* items, int count, int* kept, int* refused) {
    if (kept) *kept = 0;
    if (refused) *refused = 0;
    if (g_faulted) return -1;
    if (!check()) return -1;  // the build check, the same one the cash rows run
    Purse p;
    if (!guardedPurse(who, &p) || !p.query) return -2;
    __try {
        if (!reinterpret_cast<ReadyFn>(g_base + kReadyRva)(p.id, p.storage)) return 1;
        const uint32_t none = *reinterpret_cast<const uint32_t*>(g_base + kNoTransactionRva);
        uint32_t transaction = none;
        uint64_t tx = reinterpret_cast<NewTransactionFn>(g_base + kNewTransactionRva)(p.query, kPayReason, 0, 0);
        if (!tx) return 2;
        int added = 0, missed = 0;
        for (int i = 0; i < count; ++i) {
            const uint32_t item = items[i];
            SlotList slots;
            slots.capacity = 4;
            slots.count = 0;
            slots.data = slots.own;
            const bool found =
                reinterpret_cast<FindSlotsFn>(g_base + kFindSlotsRva)(p.query, item, 1, &slots, nullptr, nullptr) != 0;
            alignas(16) uint8_t slotCopy[kSlotSize] = {};
            uint32_t slotId = 0;
            for (uint32_t k = 0; found && slots.data && k < slots.count && k < 8; ++k) {
                const uint8_t* slot = slots.data + k * kSlotSize;
                const uint32_t id = *reinterpret_cast<const uint32_t*>(slot + 0x30);
                if (!id || !*reinterpret_cast<const uint64_t*>(slot) || !*reinterpret_cast<const uint64_t*>(slot + 8))
                    continue;
                memcpy(slotCopy, slot, kSlotSize);
                slotId = id;
                break;
            }
            if (slots.data && slots.data != slots.own) reinterpret_cast<FreeFn>(g_base + kFreeRva)(slots.data);
            if (!slotId) {
                ++missed;
                continue;
            }
            alignas(16) uint8_t change[0x200] = {};
            alignas(16) uint8_t id[16];
            memcpy(id, reinterpret_cast<const void*>(g_base + kNoItemIdRva), 16);
            reinterpret_cast<MakeChangeFn>(g_base + kMakeChangeRva)(change, item, 1, slotCopy, slotId, 0, kPayReason, id,
                                                                   0, 1);
            reinterpret_cast<AddChangeFn>(g_base + kAddChangeRva)(tx, change, 0);
            reinterpret_cast<FreeChangeFn>(g_base + kFreeChangeRva)(change);
            ++added;
        }
        if (*reinterpret_cast<const uint32_t*>(tx + kTxChangesOff))
            reinterpret_cast<CommitFn>(g_base + kCommitRva)(p.query, &transaction, &tx);
        else
            (*reinterpret_cast<DeleteTransactionFn**>(tx))[3](tx, 1);
        if (kept) *kept = added;
        if (refused) *refused = missed;
        return transaction != none ? 0 : 3;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 4;
    }
}

}

