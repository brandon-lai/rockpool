// Every species added to the pool beyond the first residents, in the order
// they spawn and update. The octopus goes first: it marks where it is
// hunting, and the small prey after it keep clear.

import type { Kind, MeshData } from '../kind';
import { brittleStars } from './brittlestar';
import { fanWorms } from './fanworm';
import type { Habitat, Species } from './habitat';
import { octopus } from './octopus';
import { puffer } from './puffer';
import { shoreCrab } from './shorecrab';
import { slugs } from './slug';
import { urchins } from './urchin';

export interface SpeciesDef {
  label: string;
  code: string;
  mesh: () => MeshData;
  /** How many to make room for (0 leaves the species out). */
  count: number;
  floats: number;
  make: (kind: Kind, habitat: Habitat) => Species;
}

export const SPECIES: SpeciesDef[] = [octopus, puffer, shoreCrab, slugs, brittleStars, urchins, fanWorms];
