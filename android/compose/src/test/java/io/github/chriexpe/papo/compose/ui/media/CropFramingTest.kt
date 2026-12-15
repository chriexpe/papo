package io.github.chriexpe.papo.compose.ui.media

import com.papo.sdk.generated.FfiCropRect
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CropFramingTest {
    private fun FfiCropRect.inside(width: Int, height: Int) =
        this.width > 0u &&
            this.height > 0u &&
            x + this.width <= width.toUInt() &&
            y + this.height <= height.toUInt()

    @Test
    fun the_whole_picture_sends_no_crop() {
        val frame = cropFrame(1200, 800, 1200f / 800, 1f, .5f, .5f)

        assertNull(frame.pixels(1200, 800))
    }

    @Test
    fun a_square_photo_from_a_wide_picture_is_its_centred_square() {
        val rect = cropFrame(4000, 3000, 1f, 1f, .5f, .5f).pixels(4000, 3000)!!

        assertEquals(FfiCropRect(500u, 0u, 3000u, 3000u), rect)
    }

    @Test
    fun a_banner_from_a_square_picture_keeps_three_to_one_inside_it() {
        val rect = cropFrame(1000, 1000, 3f, 1f, .5f, .9f).pixels(1000, 1000)!!

        assertEquals(1000u, rect.width)
        assertEquals(333u, rect.height)
        assertTrue(rect.inside(1000, 1000))
    }

    @Test
    fun a_zoomed_corner_crop_never_passes_the_picture_by_a_rounding() {
        for (zoom in listOf(1f, 1.7f, 3.3f, 6f, 9f)) {
            for (center in listOf(-1f, 0f, .999f, 1f, 2f)) {
                val rect = cropFrame(1001, 667, 1f, zoom, center, center).pixels(1001, 667)!!

                assertTrue("$zoom $center $rect", rect.inside(1001, 667))
            }
        }
    }

    @Test
    fun a_picture_reopened_on_its_crop_gives_the_same_crop() {
        val chosen = cropFrame(3000, 2000, 16f / 9, 2.5f, .3f, .7f).pixels(3000, 2000)!!

        val framing = reopenedFraming(chosen, 3000, 2000)
        val again =
            cropFrame(
                    3000,
                    2000,
                    framing.shape.aspect!!,
                    framing.zoom,
                    framing.centerX,
                    framing.centerY,
                )
                .pixels(3000, 2000)!!

        assertEquals(FrameShape.Wide, framing.shape)
        assertTrue(abs(again.x.toInt() - chosen.x.toInt()) <= 1)
        assertTrue(abs(again.y.toInt() - chosen.y.toInt()) <= 1)
        assertTrue(abs(again.width.toInt() - chosen.width.toInt()) <= 1)
        assertTrue(abs(again.height.toInt() - chosen.height.toInt()) <= 1)
    }

    @Test
    fun no_crop_reopens_the_whole_picture_in_its_own_shape() {
        assertEquals(Framing(FrameShape.Original, 1f, .5f, .5f), reopenedFraming(null, 640, 480))
    }

    @Test
    fun a_turned_picture_is_cropped_in_its_turned_pixels() {
        val turned = TurnedSize.of(4000, 3000, 1)
        assertEquals(TurnedSize(3000, 4000), turned)
        val rect =
            cropFrame(turned.width, turned.height, 1f, 1f, .5f, .5f)
                .pixels(turned.width, turned.height)!!

        assertEquals(FfiCropRect(0u, 500u, 3000u, 3000u), rect)
        assertEquals(TurnedSize(4000, 3000), TurnedSize.of(4000, 3000, 2))
    }

    @Test
    fun a_crop_of_no_shape_reopens_free_with_its_own_proportions() {
        val chosen = FfiCropRect(100u, 50u, 1300u, 700u)

        val framing = reopenedFraming(chosen, 3000, 2000)
        val again =
            cropFrame(
                    3000,
                    2000,
                    framing.freeAspect!!,
                    framing.zoom,
                    framing.centerX,
                    framing.centerY,
                )
                .pixels(3000, 2000)!!

        assertEquals(FrameShape.Free, framing.shape)
        assertTrue(abs(again.x.toInt() - 100) <= 1)
        assertTrue(abs(again.y.toInt() - 50) <= 1)
        assertTrue(abs(again.width.toInt() - 1300) <= 1)
        assertTrue(abs(again.height.toInt() - 700) <= 1)
    }

    @Test
    fun a_crop_a_pixel_off_a_shape_reopens_in_that_shape() {
        assertEquals(
            FrameShape.Square,
            reopenedFraming(FfiCropRect(0u, 0u, 2000u, 2000u), 3000, 2000).shape,
        )
    }

    @Test
    fun a_free_corner_cuts_the_side_it_is_dragged_on_and_stops_at_the_picture_and_the_smallest() {
        // A 300 × 200 frame showing the middle half of the picture.
        val crop = CropFrame(.25f, .25f, .5f, .5f)
        val frame = StageRect(50f, 100f, 300f, 200f)

        val cut = resizedCrop(crop, frame, FrameCorner.BottomRight, -150f, -100f, 48f)
        assertEquals(CropFrame(.25f, .25f, .25f, .25f), cut)

        val grown = resizedCrop(crop, frame, FrameCorner.TopLeft, -10_000f, -10_000f, 48f)
        assertEquals(0f, grown.x)
        assertEquals(0f, grown.y)
        assertEquals(.75f, grown.width, 1e-6f)

        // 48 points is less of the picture than the most zoom allows: a sixth of it holds.
        val smallest = resizedCrop(crop, frame, FrameCorner.TopRight, -10_000f, 10_000f, 48f)
        assertEquals(1 / MOST_ZOOM, smallest.width, 1e-6f)
        assertEquals(1 / MOST_ZOOM, smallest.height, 1e-6f)
        // At a larger smallest, the points hold.
        val wide = resizedCrop(crop, frame, FrameCorner.TopRight, -10_000f, 10_000f, 120f)
        assertEquals(.5f * 120f / 300f, wide.width, 1e-6f)
    }

    @Test
    fun a_shapes_own_crops_reopen_in_that_shape_whatever_the_rounding() {
        for (shape in listOf(FrameShape.Original, FrameShape.Square, FrameShape.Wide)) {
            for (step in 0 until 40) {
                val (width, height) = listOf(3001 to 1999, 1080 to 1920, 4032 to 3024)[step % 3]
                val zoom = 1f + step * 0.13f
                val center = 0.2f + (step % 7) * 0.1f
                val aspect = shape.aspect ?: (width.toFloat() / height)
                val rect =
                    cropFrame(width, height, aspect, zoom, center, 1 - center).pixels(width, height)
                        ?: continue

                assertEquals("$shape $step", shape, reopenedFraming(rect, width, height).shape)
            }
        }
    }

    @Test
    fun a_released_free_part_reopens_as_that_part() {
        val turned = TurnedSize.of(4000, 3000, 1)
        val start = cropFrame(turned.width, turned.height, turned.aspect, 1f, .5f, .5f)
        val frame = StageRect(100f, 40f, 300f, 400f)
        val part = resizedCrop(start, frame, FrameCorner.BottomRight, -120f, -60f, 56f)

        val framing = framingOf(part, turned.width, turned.height, FrameShape.Free)
        val again =
            cropFrame(
                turned.width,
                turned.height,
                framing.freeAspect!!,
                framing.zoom,
                framing.centerX,
                framing.centerY,
            )

        assertEquals(part.x, again.x, 1e-4f)
        assertEquals(part.y, again.y, 1e-4f)
        assertEquals(part.width, again.width, 1e-4f)
        assertEquals(part.height, again.height, 1e-4f)
    }

    @Test
    fun a_free_part_never_needs_more_zoom_than_the_editor_has() {
        val crop = CropFrame(0f, 0f, 1f, 1f)
        val frame = StageRect(0f, 0f, 1000f, 1000f)

        val part = resizedCrop(crop, frame, FrameCorner.BottomRight, -999f, -999f, 10f)

        assertEquals(1 / MOST_ZOOM, part.width, 1e-6f)
        assertEquals(1 / MOST_ZOOM, part.height, 1e-6f)
    }

    @Test
    fun a_crop_of_no_area_reopens_the_whole_picture() {
        assertEquals(
            Framing(FrameShape.Original, 1f, .5f, .5f),
            reopenedFraming(FfiCropRect(10u, 10u, 0u, 50u), 640, 480),
        )
    }
}
