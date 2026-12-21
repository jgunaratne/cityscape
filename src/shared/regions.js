import { City } from './sim.js';
import { census, linkKinds } from './intercity.js';

export const atlasKey = 'cityscape.regions.v1';
const cityKey = 'cityscape.city.v1';
const templates = ['nyc', 'sf', 'sea', 'la'];
const district = (name, home) => ({
  name,
  slots: { home: home.save(), nyc: null, sf: null, sea: null, la: null },
  links: [],
});

// The ordinary solo save remains authoritative while a city is open. An
// atlas transaction stores the outgoing city and the new selection together.
export class Regions {
  constructor(storage, home, generate) {
    this.storage = storage;
    this.generate = generate;
    const data = storage.getItem(atlasKey);
    this.data = data
      ? JSON.parse(data)
      : { current: 0, active: 'home', regions: [district('Coastal Union', home)] };
    this.cache = new Map();
    this.capture(home);
  }
  get region() {
    return this.data.regions[this.data.current];
  }
  get active() {
    return this.data.active;
  }
  capture(city) {
    this.region.slots[this.active] = city.save();
    this.cache.set(this.active, city);
  }
  city(slot) {
    if (!Object.hasOwn(this.region.slots, slot)) throw new Error('Choose a city on this map.');
    if (this.cache.has(slot)) return this.cache.get(slot);
    const saved = this.region.slots[slot];
    const city = saved ? City.load(saved) : this.generate(slot);
    this.cache.set(slot, city);
    return city;
  }
  refreshLinks(slot) {
    const city = this.city(slot);
    city.neighbors = this.region.links
      .filter((l) => l.a === slot || l.b === slot)
      .map((l) => {
        const partner = this.city(l.a === slot ? l.b : l.a);
        return { ...census(partner), mode: l.mode, name: partner.name };
      });
    city.refresh();
    this.region.slots[slot] = city.save();
    return city;
  }
  connections(slot) {
    return this.region.links.filter(
      (l) => (l.a === this.active && l.b === slot) || (l.b === this.active && l.a === slot),
    );
  }
  // Stage updates using copies. If persistence fails, the currently played
  // city, including its funds, must not change.
  commit(change) {
    const previous = this.data,
      cache = this.cache;
    const priorAtlas = this.storage.getItem(atlasKey);
    this.data = structuredClone(previous);
    this.cache = new Map();
    let written = false;
    try {
      change();
      const next = this.refreshLinks(this.active);
      this.storage.setItem(atlasKey, JSON.stringify(this.data));
      written = true;
      this.storage.setItem(cityKey, next.save());
      return next;
    } catch (error) {
      this.data = previous;
      this.cache = cache;
      if (written) {
        if (priorAtlas !== null) this.storage.setItem(atlasKey, priorAtlas);
        else this.storage.removeItem(atlasKey);
      }
      throw error;
    }
  }
  visit(slot) {
    const next = this.city(slot);
    this.region.slots[slot] = next.save();
    return this.commit(() => {
      this.data.active = slot;
    });
  }
  changeRegion(index) {
    if (!Number.isInteger(index) || !this.data.regions[index]) throw new Error('Unknown region.');
    return this.commit(() => {
      this.data.current = index;
      this.data.active = 'home';
    });
  }
  addRegion(name, starter = false) {
    if (this.data.regions.length >= 8) throw new Error('You can save up to eight regions here.');
    const title = name.trim().slice(0, 30);
    if (!title || this.data.regions.some((r) => r.name.toLowerCase() === title.toLowerCase()))
      throw new Error('Give your region a unique name.');
    return this.commit(() => {
      const home = new City(starter);
      if (!starter) home.name = 'River Valley';
      this.data.regions.push(district(title, home));
      this.data.current = this.data.regions.length - 1;
      this.data.active = 'home';
    });
  }
  link(slot, mode) {
    if (!Object.hasOwn(linkKinds, mode) || slot === this.active)
      throw new Error('Select a neighboring city.');
    const target = this.city(slot),
      source = this.city(this.active);
    const current = this.connections(slot).find((l) => l.mode === mode);
    const index = this.region.links.indexOf(current);
    const spec = linkKinds[mode];
    if (!current) {
      const both = [census(source), census(target)];
      if (mode === 'road' && both.some((c) => !c.roads))
        throw new Error('Build a road in both cities first.');
      if (mode === 'rail' && both.some((c) => c.rail < 2))
        throw new Error('Both cities need two connected train or subway stations.');
      if (source.money < spec.cost) throw new Error('Not enough city funds for this link.');
    }
    this.region.slots[slot] = target.save();
    return this.commit(() => {
      if (current) this.region.links.splice(index, 1);
      else {
        this.city(this.active).money -= spec.cost;
        this.region.links.push({ a: this.active, b: slot, mode });
      }
      this.refreshLinks(slot);
    });
  }
  addCity(name, terrainId) {
    const slot = ['north', 'south'].find((id) => !Object.hasOwn(this.region.slots, id));
    if (!slot) throw new Error('This region is full. Start a new region.');
    if (!['azure', ...templates].includes(terrainId)) throw new Error('Choose a landscape.');
    const city = new City(false, terrainId);
    city.name = name.trim().slice(0, 22);
    if (
      !city.name ||
      this.slots.some((id) => this.city(id).name.toLowerCase() === city.name.toLowerCase())
    )
      throw new Error('Give your new city a unique name.');
    return this.commit(() => {
      this.region.slots[slot] = city.save();
      this.data.active = slot;
    });
  }
  get slots() {
    return Object.keys(this.region.slots);
  }
}
