// What Haze knows about a capture that its public API leaves out: whether the capture is being
// drawn right now. A glass pill inside a capture must not draw that capture behind itself, or the
// render tree holds a cycle (Haze's own effect skips it the same way). The accessor is Haze 1.6's
// internal getter, reachable from Java under its compiled name; the version is pinned in
// build.gradle.kts.

package io.github.chriexpe.papo.compose;

import dev.chrisbanes.haze.HazeArea;

final class HazeAreas {
    private HazeAreas() {}

    /** Whether [area]'s content is being recorded now: anything drawn meanwhile is inside it. */
    static boolean isDrawing(HazeArea area) {
        return area.getContentDrawing$haze_release();
    }
}
