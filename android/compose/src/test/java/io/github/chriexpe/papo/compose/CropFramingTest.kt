package io.github.chriexpe.papo.compose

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

        val smallest = resizedCrop(crop, frame, FrameCorner.TopRight, -10_000f, 10_000f, 48f)
        assertEquals(.5f * 48f / 300f, smallest.width, 1e-6f)
        assertEquals(.5f * 48f / 200f, smallest.height, 1e-6f)
    }
}
