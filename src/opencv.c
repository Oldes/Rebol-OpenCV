//
// Project: Rebol/OpenCV extension
// SPDX-License-Identifier: MIT
// =============================================================================
// Entry points of the OpenCV extension.
//
//   REB_EXT defined ... standalone opencv-<arch>.rebx
//   REB_EXT absent .... compiled into the host
//
// One-time setup lives in Opencv_Init(), called from the generated `_init`
// command when the module body evaluates - not from the entry points.
//
// The entry points themselves (RX_Init, RX_Quit, RX_Abi, RX_Call of the
// library build, OS_Init_Ext_Opencv of the embedded one) are generated into
// gen-opencv.c. An older host is refused there; the minimal Rebol version is
// checked by `Needs:` of the module header.
//

#include "opencv.h"

// Symbols of the registered handle types. Declared in the generated header
// (from the spec's `c-header:`), defined here.
REBCNT Handle_cvMat           = 0;
REBCNT Handle_cvVideoCapture  = 0;
REBCNT Handle_cvVideoWriter   = 0;
REBCNT Handle_cvTrackbar      = 0;
REBCNT Handle_cvMouseCallback = 0;


// Returns plain TRUE/FALSE, NOT an RXR_* code: RXR_FALSE is 3, which is
// truthy in C. The generated handler raises an error on FALSE, so the import fails.
int Opencv_Init(void) {
	REBHSP spec;
	CLEARS(&spec);

	// Every free callback takes the HOB, not the raw data pointer.
	spec.flags = HANDLE_REQUIRES_HOB_ON_FREE;

	// The pointer to the OpenCV object is stored in the data block.
	spec.size     = sizeof(void*);
	spec.free     = cvMat_free;
	spec.mold     = cvMat_mold;
	spec.get_path = cvMat_get_path;
	Handle_cvMat  = RL_REGISTER_HANDLE_SPEC(cb_cast("cvMat"), &spec, sizeof(spec));
	if (!IS_HANDLE_REGISTERED(Handle_cvMat)) return FALSE;

	spec.mold     = Common_mold;

	spec.free     = cvVideoCapture_free;
	spec.get_path = cvVideoCapture_get_path;
	Handle_cvVideoCapture = RL_REGISTER_HANDLE_SPEC(cb_cast("cvVideoCapture"), &spec, sizeof(spec));
	if (!IS_HANDLE_REGISTERED(Handle_cvVideoCapture)) return FALSE;

	spec.free     = cvVideoWriter_free;
	spec.get_path = NULL;
	Handle_cvVideoWriter = RL_REGISTER_HANDLE_SPEC(cb_cast("cvVideoWriter"), &spec, sizeof(spec));
	if (!IS_HANDLE_REGISTERED(Handle_cvVideoWriter)) return FALSE;

	// These two keep their whole state inline in the data block.
	spec.size     = sizeof(CTX_TRACKBAR);
	spec.free     = cvTrackbar_free;
	spec.get_path = NULL;
	Handle_cvTrackbar = RL_REGISTER_HANDLE_SPEC(cb_cast("cvTrackbar"), &spec, sizeof(spec));
	if (!IS_HANDLE_REGISTERED(Handle_cvTrackbar)) return FALSE;

	spec.size     = sizeof(CTX_MOUSECALLBACK);
	spec.free     = cvMouseCallback_free;
	spec.get_path = cvMouseCallback_get_path;
	Handle_cvMouseCallback = RL_REGISTER_HANDLE_SPEC(cb_cast("cvMouseCallback"), &spec, sizeof(spec));
	if (!IS_HANDLE_REGISTERED(Handle_cvMouseCallback)) return FALSE;

	return TRUE;
}