#include "MissionLoop.h"

#include <cstdlib>
#include <iostream>
#include <stdexcept>
#include <utility>

using namespace openlrr::sim;

#define CHECK(...) do { if (!(__VA_ARGS__)) { \
    std::cerr << "CHECK failed at " << __FILE__ << ':' << __LINE__ << ": " << #__VA_ARGS__ << '\n'; \
    std::exit(1); } } while (false)

namespace {

MissionConfig fixture() {
    // Synthetic board. The fifth crystal needs a second wall after the first
    // breaks; the loose crystal in the sealed enclosure must never count.
    constexpr Tile f{Surface::floor, 0, 0}, w{Surface::drillable, 4, 4},
                   v{Surface::drillable, 3, 1}, s{};
    return {7, 5, {
        s,s,s,s,s,s,s,
        s,f,f,w,v,s,s,
        s,f,s,s,s,s,s,
        s,f,f,f,s,{Surface::floor, 0, 1},s,
        s,s,s,s,s,s,s,
    }, {1,1}, {1,3}, 5};
}

void advance_until_idle(MissionLoop& sim) {
    for (int i = 0; i < 50 && sim.task() != Task::idle; ++i) sim.tick();
    CHECK(sim.task() == Task::idle);
}

struct Summary {
    std::uint32_t deposits{};
    TilePos end;
    bool won{};
    friend bool operator==(Summary, Summary) = default;
};

Summary play() {
    MissionLoop sim(fixture());
    CHECK(sim.phase() == Phase::briefing);
    CHECK(sim.drill({3,1}) == Order::not_active);
    CHECK(sim.haul({5,3}) == Order::not_active);
    sim.tick();
    CHECK(sim.raider() == TilePos{1,1});
    CHECK(sim.start() && !sim.start());

    CHECK(sim.drill({4,1}) == Order::no_route);
    CHECK(sim.haul({5,3}) == Order::no_route);
    CHECK(sim.drill({2,1}) == Order::invalid_target);
    CHECK(!sim.tile({7,0}));
    CHECK(sim.drill({3,1}) == Order::accepted);
    CHECK(sim.drill({3,1}) == Order::busy);
    CHECK(sim.task() == Task::moving);
    sim.tick();
    CHECK(sim.raider() == TilePos{2,1});
    CHECK(sim.drill_progress({3,1}) == 0);
    sim.tick();
    CHECK(sim.drill_progress({3,1}) == 1 && sim.cancel());
    CHECK(sim.drill({3,1}) == Order::accepted);
    sim.tick(); sim.tick();
    CHECK(sim.tile({3,1})->surface == Surface::drillable);
    CHECK(sim.drill_progress({3,1}) == 3);
    sim.tick();
    CHECK(sim.tile({3,1})->surface == Surface::floor);
    CHECK(sim.tile({3,1})->crystals == 4 && sim.deposited() == 0);

    for (std::uint32_t recorded = 0; recorded < 4; ++recorded) {
        CHECK(sim.haul({3,1}) == Order::accepted);
        for (int i = 0; i < 50 && !sim.carrying_crystal(); ++i) sim.tick();
        CHECK(sim.carrying_crystal() && sim.deposited() == recorded);
        CHECK(!sim.cancel()); // Never destroys a carried resource.
        advance_until_idle(sim);
        CHECK(!sim.carrying_crystal() && sim.deposited() == recorded + 1);
        CHECK(sim.phase() == Phase::active);
    }
    CHECK(sim.tile({3,1})->crystals == 0);
    CHECK(sim.haul({3,1}) == Order::invalid_target);
    CHECK(sim.drill({4,1}) == Order::accepted);
    advance_until_idle(sim);
    CHECK(sim.haul({4,1}) == Order::accepted);
    advance_until_idle(sim);
    CHECK(sim.phase() == Phase::completed);
    CHECK(sim.haul({4,1}) == Order::not_active);
    CHECK(sim.raider() == TilePos{1,3} && sim.deposited() == 5);
    CHECK(sim.tile({5,3})->crystals == 1);
    sim.tick();
    return {sim.deposited(), sim.raider(), sim.phase() == Phase::completed};
}

void invalid_configs() {
    for (int i = 0; i < 9; ++i) {
        auto cfg = fixture();
        switch (i) {
        case 0: cfg.width = 0; break;
        case 1: cfg.width = cfg.height = 0xffffffffu; break;
        case 2: cfg.tiles.clear(); break;
        case 3: cfg.raider = {7,1}; break;
        case 4: cfg.storage = {0,0}; break;
        case 5: cfg.crystals_required = 0; break;
        case 6: cfg.tiles[10].drill_ticks = 0; break;
        case 7: cfg.tiles[0].crystals = 1; break;
        case 8: cfg.tiles[0].surface = static_cast<Surface>(255); break;
        }
        bool rejected{};
        try { MissionLoop sim(std::move(cfg)); }
        catch (const std::invalid_argument&) { rejected = true; }
        CHECK(rejected);
    }
}

} // namespace

int main() {
    invalid_configs();
    const auto a = play();
    const auto b = play();
    CHECK(a == b);
    std::cout << "Synthetic playthrough: two walls, " << a.deposits
              << " stored crystals, objective complete, deterministic replay\n";
}
