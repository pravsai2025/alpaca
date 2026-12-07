// Axis-separated collision for upright boxes (player + enemies) against static Box3 colliders.
// `pos` is the feet position; the body spans [x±r, y..y+h, z±r].
const EPS = 1e-4;

function overlaps(pos, r, h, b) {
  return (
    pos.x - r < b.max.x - EPS && pos.x + r > b.min.x + EPS &&
    pos.y < b.max.y - EPS && pos.y + h > b.min.y + EPS &&
    pos.z - r < b.max.z - EPS && pos.z + r > b.min.z + EPS
  );
}

/** Moves `pos` along one axis and pushes it out of any collider. Returns the box hit, or null. */
export function moveAxis(pos, axis, amount, r, h, colliders) {
  if (amount === 0) return null;
  pos[axis] += amount;
  let hit = null;
  for (const b of colliders) {
    if (!overlaps(pos, r, h, b)) continue;
    hit = b;
    if (axis === 'y') pos.y = amount > 0 ? b.min.y - h : b.max.y;
    else pos[axis] = amount > 0 ? b.min[axis] - r : b.max[axis] + r;
  }
  return hit;
}
