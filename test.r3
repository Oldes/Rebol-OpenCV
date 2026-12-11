Rebol [
	Title:   "Rebol/OpenCV extension test"
	Purpose: {
		Exercises the extension's commands, the path accessors of the cvMat
		and cvVideoCapture handles, the in-memory codecs and the Rebol codecs
		registered by the module.

		Writes its temporary files into %build/.

		Usage:
			r3 test.r3               ;; the self-contained build
			r3 test.r3 --shared      ;; dynamic build
			r3 test.r3 --torture     ;; with recycle/torture (finds GC errors)

		Exits with 1 if any test failed, so it can gate CI.
	}
]

print ["Running test on Rebol build:" mold to-block system/build]
system/options/quiet: false
system/options/log/rebol: 4

CI?: any [
	"true" = get-env "CI"
	"true" = get-env "GITHUB_ACTIONS"
	"true" = get-env "TRAVIS"
	"true" = get-env "CIRCLECI"
	"true" = get-env "GITLAB_CI"
]

if modules-dir: get-env 'REBOL_MODULES_DIR [
    system/options/modules: dirize to-rebol-file modules-dir
    ls (system/options/modules)
]

;; make sure that we load a fresh extension - the module directory may hold a
;; previously installed copy
try [system/modules/opencv: none]
try [system/modules/opencv-shared: none]

args: system/options/args
? args
static?: not find args "--shared"
if find args "--torture" [recycle/torture] ;; to detect GC related errors

;; `import` takes its name literally (`import opencv`), so an expression
;; must be in parentheses
cv: import (either static? ['opencv]['opencv-shared])

make-dir %build/

;;=============================================================================
;; Minimal self-contained harness
;;=============================================================================

test-count: 0
fail-count: 0
skip-count: 0
failed: copy []

group: func ["Starts a named group of tests" name [string!]][
	print ajoin [lf as-yellow "== " as-yellow name]
]

;; NOTE: plain `func` with explicit locals - `function` would collect the
;; counter set-words as locals and the totals would never move.
;;
;; A test block must EVALUATE to true; anything else counts as a failure and
;; is printed as the detail, so a check can hand back a string saying what
;; went wrong. Never use `return` inside one - it would return from
;; `--test--` itself and the result would never be counted.
--test--: func [
	"Passes when the code block evaluates to true"
	name [string!]
	code [block!]
	/local result
][
	test-count: test-count + 1
	result: try code
	case [
		error? :result [
			fail-count: fail-count + 1
			append failed name
			print [as-red "[FAIL]" name]
			print [as-red "      " mold/flat :result]
		]
		:result = true [
			print [as-green "[ ok ]" name]
		]
		true [
			fail-count: fail-count + 1
			append failed name
			print [as-red "[FAIL]" name "=>" mold/flat/part :result 60]
		]
	]
	:result
]

--skip--: func ["Counts a test which cannot run here" name [string!]][
	skip-count: skip-count + 1
	print [as-purple "[skip]" name]
]

--rejects--: func [
	"Checks that the code is refused with an error"
	label [string!]
	code  [block!]
][
	--test-- ajoin [label " is refused"] compose/only [error? try (code)]
]

;; Compares a result with what it should be and hands back the actual value
;; when they differ, so the failure line shows it.
is?: func ["Compares a value with the expected one" value expected][
	any [value == expected  ajoin ["got " mold/flat/part value 60]]
]

error-id?: func ["Id of the error the code raises, or none" code [block!] /local e][
	all [error? e: try code  e/id]
]

summary: does [
	print ajoin [lf as-yellow "-----------------------------------------------------------------------------"]
	print [
		"tests:" test-count
		as-green ajoin ["passed: " test-count - fail-count - skip-count]
		either fail-count > 0 [as-red ajoin ["failed: " fail-count]][ajoin ["failed: " fail-count]]
		as-purple ajoin ["skipped: " skip-count]
	]
	if fail-count > 0 [
		print as-red ajoin ["^/Failed tests:^/  " mold/flat failed]
	]
	print ""
	quit/return either fail-count > 0 [1][0]
]

;;=============================================================================
group "Basic info & utilities"
;;=============================================================================

--test-- "module imported"                [module? cv]
--test-- "getVersionString returns string" [string? cv/getVersionString]
--test-- "version returns tuple"           [tuple? cv/version]
--test-- "version has 3 parts"             [is? length? cv/version 3]
--test-- "version matches getVersionString" [
	any [
		did find/match cv/getVersionString form cv/version
		reform ["version" cv/version "string" mold cv/getVersionString]
	]
]
--test-- "getBuildInformation returns string" [string? cv/getBuildInformation]

inf: cv/info
print ["OpenCV info:" mold inf]
--test-- "info returns block"                  [block? inf]
--test-- "info/version matches version"        [is? inf/version cv/version]
--test-- "info/cpus is positive"               [all [integer? inf/cpus  inf/cpus > 0]]
--test-- "info/threads matches getNumThreads"  [is? inf/threads cv/getNumThreads]
--test-- "info/optimized matches useOptimized" [is? inf/optimized cv/useOptimized]
--test-- "info/parallel is a string"           [string? inf/parallel]
--test-- "info/cpu-features is a string"       [string? inf/cpu-features]
foreach key [video-backends video-cameras video-streams video-writers][
	--test-- ajoin ["info/" key " is a block of words"] compose [
		all [block? b: select inf (to lit-word! key)  parse b [any word!]]
	]
]
--test-- "the built-in MJPEG writer is listed" [did find inf/video-writers 'CV_MJPEG]

original-log: cv/getLogLevel
--test-- "getLogLevel returns integer"     [integer? original-log]
--test-- "setLogLevel returns the previous level" [
	is? cv/setLogLevel cv/LOG_LEVEL_ERROR original-log
]
--test-- "getLogLevel reads the new level" [is? cv/getLogLevel cv/LOG_LEVEL_ERROR]
--test-- "setLogLevel restores the level" [
	cv/setLogLevel original-log
	is? cv/getLogLevel original-log
]
--rejects-- "setLogLevel above verbose" [cv/setLogLevel 7]
--rejects-- "setLogLevel below silent"  [cv/setLogLevel -1]
--test-- "a rejected level leaves the level alone" [is? cv/getLogLevel original-log]

original-threads: cv/getNumThreads
--test-- "setNumThreads returns the previous count" [is? cv/setNumThreads 0 original-threads]
;; NOTE: what getNumThreads reports after `setNumThreads 0` depends on the
;; parallel backend (1 with pthreads, the TBB arena size with TBB), so it is
;; not tested here.
--test-- "a negative count resets to the default" [
	cv/setNumThreads -1
	is? cv/getNumThreads original-threads
]
--test-- "results do not depend on the thread count" [
	big: cv/resize cv/imread %image/lena.jpeg 1000x1000  ;; runs before `mat` is loaded
	cv/setNumThreads 0
	a: cv/GaussianBlur big none 9x9 3.0 3.0
	cv/setNumThreads -1
	b: cv/GaussianBlur big none 9x9 3.0 3.0
	a/binary = b/binary
]
cv/setNumThreads original-threads
--test-- "getTickCount returns integer"    [integer? cv/getTickCount]
--test-- "getTickFrequency returns decimal" [decimal? cv/getTickFrequency]
--test-- "getNumThreads returns integer"   [integer? cv/getNumThreads]
--test-- "useOptimized returns logic"      [logic? cv/useOptimized]

original-opt: cv/useOptimized
--test-- "setUseOptimized flips the flag" [
	cv/setUseOptimized not original-opt
	cv/useOptimized = not original-opt
]
--test-- "setUseOptimized restores the flag" [
	cv/setUseOptimized original-opt
	cv/useOptimized = original-opt
]

--test-- "setLogLevel above verbose is out-of-range" [is? error-id? [cv/setLogLevel 7] 'out-of-range]

;;=============================================================================
group "Matrix creation & properties"
;;=============================================================================

m1: cv/Matrix 320x240
--test-- "Matrix from pair returns handle" [handle? m1]
--test-- "Matrix size from pair"           [is? m1/size 320x240]
--test-- "Matrix width"                    [is? m1/width 320]
--test-- "Matrix height"                   [is? m1/height 240]
--test-- "Matrix channels (default BGRA)"  [is? m1/channels 4]
--test-- "Matrix depth CV_8U"              [m1/depth = 'CV_8U]
--test-- "Matrix is not submatrix"         [not m1/is-submatrix]
--test-- "Matrix total elements (320*240)" [is? m1/total 76800]
--test-- "Matrix binary data accessible"   [binary? m1/binary]
--test-- "Matrix vector accessible"        [vector? m1/vector]
--test-- "Matrix image! accessible"        [image? m1/image]
--test-- "a matrix too wide for an image! has no image" [
	mw: cv/Matrix 65536x1                      ;; image! is at most 65535 wide
	all [none? mw/image  none? cv/get-property mw cv/MAT_IMAGE]
]
--test-- "the widest image! still works" [
	mw: cv/Matrix 65535x1
	is? mw/image/size 65535x1
]

m2: cv/Matrix [100x200 CV_8UC1]
--test-- "Matrix from block spec"          [handle? m2]
--test-- "Matrix size from block"          [is? m2/size 100x200]
--test-- "Matrix single channel"           [is? m2/channels 1]
--test-- "Matrix depth CV_8U from block"   [m2/depth = 'CV_8U]

m3: cv/Matrix [50x50 CV_32FC3]
--test-- "Matrix float type"               [handle? m3]
--test-- "Matrix type CV_32FC3"            [m3/type = 'CV_32FC3]

v: make vector! [uint8! 30000]
m4: cv/Matrix [100x100 :v]
--test-- "Matrix from vector data"         [handle? m4]
--test-- "Matrix size from vector"         [is? m4/size 100x100]

;; literal binary is copied, not shared
spec: [2x2 CV_8UC1 #{01020304}]
mb: cv/Matrix spec
--test-- "Matrix from literal binary has the data"   [is? mb/binary #{01020304}]
--test-- "Matrix leaves the source binary untouched" [is? spec/3 #{01020304}]
--test-- "Short data is repeated" [
	mr: cv/Matrix [2x2 CV_8UC1 #{0102}]
	is? mr/binary #{01020102}
]
--test-- "Shared binary starts at its index" [
	b: next #{FF01020304}
	ms: cv/Matrix [2x2 CV_8UC1 :b]
	is? to block! ms/vector [1 2 3 4]
]

img: make image! 64x64
m5: cv/Matrix img
--test-- "Matrix from image!"              [handle? m5]
--test-- "Matrix size from image"          [is? m5/size 64x64]

--test-- "Matrix from image! keeps the image alive" [
	mi: cv/Matrix make image! [8x8 255.0.0]
	loop 3 [make image! 512x512  recycle]
	any [
		all [binary? b: mi/binary  256 = length? b  #{0000FF} = copy/part b 3]
		ajoin ["got " mold/flat/part :b 40]
	]
]
--test-- "Matrix from vector returns a byte binary" [
	vf: make vector! [decimal! 32 [1.0 2.0 3.0 4.0]]
	mv: cv/Matrix [2x2 :vf]
	is? length? mv/binary 16
]

m6: cv/Matrix m1
--test-- "Matrix copy from handle"         [handle? m6]
--test-- "Matrix copy same size"           [is? m6/size m1/size]

sub: cv/Matrix [:m1 [10x20 30x40]]
--test-- "Submatrix from get-word handle and rectangle" [handle? sub]
--test-- "Submatrix has the rectangle's size"           [is? sub/size 30x40]
--test-- "Submatrix reports is-submatrix"               [sub/is-submatrix]
--test-- "Submatrix from reduced spec (handle value, not get-word)" [
	sub2: cv/Matrix reduce [m1 [10x20 30x40]]
	is? sub2/size 30x40
]
--rejects-- "Submatrix without rectangle"  [cv/Matrix [:m1]]
--rejects-- "Submatrix outside the source" [cv/Matrix [:m1 [300x200 100x100]]]
--rejects-- "Submatrix with negative size" [cv/Matrix [:m1 [0x0 -1x10]]]
--rejects-- "Matrix with invalid block"    [cv/Matrix [invalid-spec]]

--test-- "invalid matrix spec is invalid-arg"  [is? error-id? [cv/Matrix [invalid-spec]] 'invalid-arg]
--test-- "unknown matrix type is invalid-arg"  [is? error-id? [cv/Matrix [2x2 CV_XYZ]] 'invalid-arg]
--test-- "missing size is invalid-arg"         [is? error-id? [cv/Matrix [CV_8UC1 #{00}]] 'invalid-arg]
--test-- "short shared binary is invalid-arg" [
	short: #{00}
	is? error-id? [cv/Matrix [4x4 CV_8UC1 :short]] 'invalid-arg
]

cv/free m6
--test-- "Freed handle reads as none"      [none? m6/size]

m7: cv/Matrix [3x2 CV_8UC3]
--test-- "mold of a matrix shows its size and type" [did find mold m7 " 3x2 CV_8UC3"]
--test-- "mold of a pair-made matrix" [did find mold cv/Matrix 4x5 " 4x5 CV_8UC4"]
--test-- "mold of two matrices differs by the address" [
	m8: cv/Matrix [3x2 CV_8UC3]
	not equal? mold m7 mold m8
]
cv/free m7
cv/free m8
--test-- "mold of a released matrix" [cv/free m7  not find mold m7 "CV_8UC3"]

;;=============================================================================
group "Image I/O"
;;=============================================================================

mat: cv/imread %image/lena.jpeg

v: mat/vector                                  ;; 512x512 CV_8UC3 -> shape 1536x512
--test-- "Matrix [type :vector] inverts mat/vector" [
	mv: cv/Matrix [CV_8UC3 :v]
	all [mv/size = mat/size  mv/type = 'CV_8UC3  mv/binary = mat/binary]
]
--test-- "the type word gives the channels" [
	mv: cv/Matrix [CV_8UC1 :v]
	all [mv/size = 1536x512  mv/channels = 1]
]
--test-- "a view not at its head is one row" [
	nv: skip v 1536
	mv: cv/Matrix [CV_8UC3 :nv]
	is? mv/size 261632x1
]
--test-- "a size pair and a matching type word" [
	mv: cv/Matrix [512x512 CV_8UC3 :v]
	is? mv/type 'CV_8UC3
]
--test-- "a type word of another depth is invalid-arg"      [is? error-id? [cv/Matrix [CV_32FC3 :v]] 'invalid-arg]
--test-- "a type word contradicting the size"               [is? error-id? [cv/Matrix [512x512 CV_8UC1 :v]] 'invalid-arg]
--test-- "a shaped vector without a type word needs a size" [is? error-id? [cv/Matrix [:v]] 'invalid-arg]
--test-- "columns not divisible by the channels" [
	vs: #(u8! 5x2 [0 0 0 0 0  0 0 0 0 0])     ;; 5 columns, 3 channels don't fit
	is? error-id? [cv/Matrix [CV_8UC3 :vs]] 'invalid-arg
]

--test-- "imread loads image"              [handle? mat]
--test-- "imread mat converts to image"    [image? mat/image]
--test-- "imread grayscale" [
	mat-gray: cv/imread/with %image/lena.jpeg cv/IMREAD_GRAYSCALE
	all [handle? mat-gray  1 = mat-gray/channels]
]
--test-- "imread/image returns rebol image" [image? cv/imread/image %image/lena.jpeg]

--test-- "imwrite saves file" [
	cv/imwrite %build/test-save.png mat
	did exists? %build/test-save.png
]
--test-- "imread round-trip same size" [
	mat-loaded: cv/imread %build/test-save.png
	is? mat-loaded/size mat/size
]

--test-- "imread honours the string index" [
	handle? cv/imread next "Ximage/lena.jpeg"
]
--test-- "imread honours the file index" [
	handle? cv/imread next %Ximage/lena.jpeg
]
--test-- "imwrite takes an absolute Rebol path" [
	file: join what-dir %build/test-abs.png
	cv/imwrite file mat
	did exists? file
]
--test-- "imread resolves a relative file against what-dir" [
	old: what-dir
	change-dir %image/
	m: cv/imread %lena.jpeg
	change-dir old
	handle? m
]

--test-- "imread/image of a grayscale read" [
	img: cv/imread/image/with %image/lena.jpeg cv/IMREAD_GRAYSCALE
	any [all [image? img  img/size = mat/size]  ajoin ["got " mold/flat/part :img 40]]
]
--test-- "imread/image of a 16-bit PNG is scaled to 8 bits" [
	cv/imwrite %build/test-16.png cv/Matrix [4x4 CV_16UC1 #{FFFF}]
	img: cv/imread/image %build/test-16.png
	any [all [image? img  255 = first img/1]  ajoin ["got " mold/flat/part :img 40]]
]
--test-- "imread/image of a grayscale read has the gray pixels" [
	gray-mat: cv/imread/with %image/lena.jpeg cv/IMREAD_GRAYSCALE
	img: cv/imread/image/with %image/lena.jpeg cv/IMREAD_GRAYSCALE
	any [img = gray-mat/image  "pixels differ"]
]
--test-- "imread/image of a 16-bit PNG is scaled to 8 bits" [
	cv/imwrite %build/test-16.png cv/Matrix [2x1 CV_16UC1 #{0000FFFF}]
	img: cv/imread/image %build/test-16.png
	any [
		all [image? img  img/1 = 0.0.0.255  img/2 = 255.255.255.255]
		ajoin ["got " mold/flat/part :img 60]
	]
]

--test-- "OpenCV failure stays command-fail" [
	is? error-id? [cv/Matrix [:mat [10000x10000 10x10]]] 'command-fail
]
--test-- "imencode without format is invalid-arg" [is? error-id? [cv/imencode "" mat] 'invalid-arg]

;; --- errors ---
--test-- "imread of a missing file is cannot-open" [
	is? error-id? [cv/imread %no-such-file.png] 'cannot-open
]
--test-- "the error names the file" [
	e: try [cv/imread %no-such-file.png]
	all [error? e  e/arg1 = %no-such-file.png  string? e/arg2]
]
--test-- "imread/image of a missing file" [
	is? error-id? [cv/imread/image %no-such-file.png] 'cannot-open
]
--test-- "imread of a file which is not an image" [
	write %tmp-not-image.png "hello"
	also is? error-id? [cv/imread %tmp-not-image.png] 'cannot-open
		delete %tmp-not-image.png
]
--test-- "imreadmulti of a missing file" [
	is? error-id? [cv/imreadmulti %no-such-file.tiff] 'cannot-open
]
--test-- "imwrite into a missing folder is write-error" [
	is? error-id? [cv/imwrite %no-such-dir/x.png cv/Matrix 4x4] 'write-error
]
--test-- "imwrite of a released matrix is invalid-arg" [
	m: cv/Matrix 4x4  cv/free m
	is? error-id? [cv/imwrite %x.png m] 'invalid-arg
]

;;=============================================================================
group "Multi-page TIFF"
;;=============================================================================

pages: cv/imreadmulti %image/2page.tiff
--test-- "imreadmulti returns 2 pages"     [is? length? pages 2]
--test-- "imreadmulti pages are handles"   [all [handle? pages/1  handle? pages/2]]
pages: cv/imreadmulti/image %image/2page.tiff
--test-- "imreadmulti/image returns 2 pages" [is? length? pages 2]
--test-- "imreadmulti/image pages are images" [all [image? pages/1  image? pages/2]]

--test-- "imreadmulti block starts at its head" [is? index? cv/imreadmulti %image/2page.tiff 1]
--test-- "imreadmulti/image of grayscale pages" [
	pages: cv/imreadmulti/image/with %image/2page.tiff cv/IMREAD_GRAYSCALE
	all [2 = length? pages  image? pages/1  image? pages/2]
]

;;=============================================================================
group "Color conversion"
;;=============================================================================

gray: cv/cvtColor mat none cv/COLOR_BGR2GRAY
--test-- "cvtColor BGR2GRAY is single channel" [is? gray/channels 1]
--test-- "cvtColor BGR2HLS is 3 channel" [
	hls: cv/cvtColor mat none cv/COLOR_BGR2HLS
	is? hls/channels 3
]
--test-- "cvtColor BGR2HSV is 3 channel" [
	hsv: cv/cvtColor mat none cv/COLOR_BGR2HSV
	is? hsv/channels 3
]

;;=============================================================================
group "Image transforms"
;;=============================================================================

--test-- "resize by percent" [
	resized: cv/resize mat 50%
	resized/size = (mat/size * 50%)
]
--test-- "resize explicit size" [
	resized: cv/resize mat 100x100
	is? resized/size 100x100
]
--test-- "resize with INTER_NEAREST" [handle? cv/resize/with mat 50% cv/INTER_NEAREST]
--test-- "flip horizontal keeps the size" [
	flipped: cv/flip mat none 1
	is? flipped/size mat/size
]
--test-- "flip vertical"                   [handle? cv/flip mat none 0]
--test-- "flip both axes"                  [handle? cv/flip mat none -1]

;;=============================================================================
group "Image filtering"
;;=============================================================================

--test-- "blur keeps the size" [
	blurred: cv/blur mat none 5
	is? blurred/size mat/size
]
--test-- "GaussianBlur"    [handle? cv/GaussianBlur mat none 5x5 1.0 0.0]
--test-- "medianBlur"      [handle? cv/medianBlur mat none 5]
--test-- "bilateralFilter" [handle? cv/bilateralFilter mat none 9 75 75]
--test-- "filter2D sharpen" [
	kernel-data: #(float! [
		 0 -1  0
		-1  5 -1
		 0 -1  0
	])
	kernel: cv/Matrix [3x3 :kernel-data]
	sharp: cv/filter2D mat none -1 kernel -1x-1 0
	cv/free kernel
	handle? sharp
]

;;=============================================================================
group "Edge detection & thresholding"
;;=============================================================================

edges: cv/Canny gray none 50 200
--test-- "Canny output is single channel"  [is? edges/channels 1]
--test-- "Canny output same size"          [is? edges/size gray/size]
--test-- "threshold binary is single channel" [
	thresh: cv/threshold gray none 128 255 cv/THRESH_BINARY
	is? thresh/channels 1
]
--test-- "threshold binary inverse" [handle? cv/threshold gray none 128 255 cv/THRESH_BINARY_INV]
--test-- "threshold trunc"          [handle? cv/threshold gray none 100 255 cv/THRESH_TRUNC]

;;=============================================================================
group "Arithmetic & bitwise ops"
;;=============================================================================

--test-- "add keeps the size" [
	added: cv/add mat mat none
	is? added/size mat/size
]
--rejects-- "add with different channel counts" [cv/add mat gray none]
--test-- "subtract"     [handle? cv/subtract mat mat none]
--test-- "multiply"     [handle? cv/multiply mat mat none]
--test-- "divide"       [handle? cv/divide mat mat none]
--test-- "absdiff"      [handle? cv/absdiff mat mat none]
--test-- "addWeighted"  [handle? cv/addWeighted mat 0.5 mat 0.5 0 none]
--test-- "bitwise-and"  [handle? cv/bitwise-and mat mat none]
--test-- "bitwise-or"   [handle? cv/bitwise-or mat mat none]
--test-- "bitwise-xor"  [handle? cv/bitwise-xor mat mat none]
--test-- "bitwise-not"  [handle? cv/bitwise-not mat none]

--test-- "bitwise-not/mask leaves unmasked pixels" [
	src:  cv/Matrix [2x1 CV_8UC1 #{0000}]
	dst:  cv/Matrix [2x1 CV_8UC1 #{1111}]
	mask: cv/Matrix [2x1 CV_8UC1 #{FF00}]
	cv/bitwise-not/mask src dst mask
	is? dst/binary #{FF11}
]

;; masked op into a new destination: unmasked elements must be zero
src:  cv/Matrix [64x64 CV_8UC1 #{01}]          ;; filled with 1
mb:   append/dup copy #{} 0 4096  mb/1: 255
mask: cv/Matrix [64x64 CV_8UC1 :mb]            ;; only the first element set
junk: cv/add src src none                      ;; OpenCV-allocated, all 2
cv/free junk                                   ;; leave non-zero memory behind
res:  cv/add/mask src src none mask
--test-- "masked element computed"                       [is? res/binary/1 2]
--test-- "unmasked element of a new destination is zero" [is? res/binary/2 0]

--test-- "absdiff into a new destination" [
	a: cv/Matrix [2x1 CV_8UC1 #{0510}]
	b: cv/Matrix [2x1 CV_8UC1 #{0A02}]
	r: cv/absdiff a b none
	any [all [handle? r  r/binary = #{050E}]  ajoin ["got " mold/flat/part :r 40]]
]
--test-- "absdiff returns the given destination" [
	d: cv/Matrix [2x1 CV_8UC1 #{0000}]
	r: cv/absdiff a b d
	all [d/binary = #{050E}  r/binary = #{050E}]
]

--test-- "multiply without /scale" [
	a: cv/Matrix [2x1 CV_8UC1 #{0203}]
	r: cv/multiply a a none
	is? r/binary #{0409}
]
--test-- "multiply/scale" [
	r: cv/multiply/scale a a none 2
	is? r/binary #{0812}
]
--test-- "divide/scale" [
	r: cv/divide/scale a a none 10
	is? r/binary #{0A0A}
]

;;=============================================================================
group "Matrix analysis"
;;=============================================================================

--test-- "mean has 3 values (BGR)" [
	means: cv/mean mat
	all [block? means  3 = length? means]
]
--test-- "minMaxLoc returns block" [block? cv/minMaxLoc gray]
--test-- "normalize"               [handle? cv/normalize gray none 0 255 cv/NORM_MINMAX]
--test-- "convertScaleAbs"         [handle? cv/convertScaleAbs gray none 1.0 0]
--test-- "convertTo changes type" [
	cvt: cv/convertTo gray none cv/CV_32F 1.0 0.0
	cvt/type = 'CV_32FC1
]
--test-- "max" [handle? cv/max mat mat none]
--test-- "min" [handle? cv/min mat mat none]

;;=============================================================================
group "Color maps"
;;=============================================================================

--test-- "applyColorMap JET is 3 channel" [
	cmapped: cv/applyColorMap gray none cv/COLORMAP_JET
	is? cmapped/channels 3
]
--test-- "applyColorMap HOT" [handle? cv/applyColorMap gray none cv/COLORMAP_HOT]

;;=============================================================================
group "Morphological operations"
;;=============================================================================

kernel-el: cv/getStructuringElement cv/MORPH_RECT 5 -1x-1
--test-- "getStructuringElement" [handle? kernel-el]
--test-- "dilate" [handle? cv/dilate gray none kernel-el -1x-1 1]
--test-- "erode"  [handle? cv/erode  gray none kernel-el -1x-1 1]
cv/free kernel-el

;;=============================================================================
group "QR code"
;;=============================================================================

qr-data: "https://github.com/Oldes/Rebol-OpenCV/"
qr: cv/qrcode-encode qr-data
qr-big: cv/resize/with qr 600% cv/INTER_NEAREST  ;; resized so it is decodable
--test-- "qrcode-encode returns handle"  [handle? qr]
--test-- "qrcode-decode from cvMat"      [is? cv/qrcode-decode qr-big qr-data]
--test-- "qrcode-decode from image!"     [is? cv/qrcode-decode qr-big/image qr-data]
--test-- "qrcode-decode from file" [
	cv/imwrite %build/test-qrcode.png qr-big
	is? cv/qrcode-decode %build/test-qrcode.png qr-data
]
--test-- "qrcode-decode of a missing file is cannot-open" [
	is? error-id? [cv/qrcode-decode %no-such-file.png] 'cannot-open
]
--test-- "qrcode-decode with no code is none" [none? cv/qrcode-decode cv/Matrix [64x64 CV_8UC1]]

;;=============================================================================
group "get-property constants"
;;=============================================================================

--test-- "get-property MAT_SIZE"     [is? cv/get-property mat cv/MAT_SIZE mat/size]
--test-- "get-property MAT_CHANNELS" [is? cv/get-property mat cv/MAT_CHANNELS mat/channels]
--test-- "get-property MAT_TYPE"     [(cv/get-property mat cv/MAT_TYPE) = mat/type]
--test-- "get-property MAT_DEPTH"    [(cv/get-property mat cv/MAT_DEPTH) = mat/depth]
--test-- "get-property MAT_DEPTH is a word" [word? cv/get-property mat cv/MAT_DEPTH]
--test-- "get-property MAT_BINARY"   [binary? cv/get-property mat cv/MAT_BINARY]
--test-- "get-property MAT_IMAGE"    [image?  cv/get-property mat cv/MAT_IMAGE]
--test-- "get-property MAT_VECTOR"   [vector? cv/get-property mat cv/MAT_VECTOR]

;;=============================================================================
group "Released handles"
;;=============================================================================

cv/free m1
--test-- "resize of a freed handle is invalid-arg" [is? error-id? [cv/resize m1 50%] 'invalid-arg]

--rejects-- "resize of a freed handle" [cv/resize m1 50%]
--rejects-- "imencode of a released handle" [cv/imencode %.png m6]

;; a released handle must not come back as a newly allocated one
m: cv/Matrix 4x4
cv/free m
n: cv/Matrix 8x8   ;; used to get the same HOB as `m`
--test-- "released handle stays released after a new allocation" [none? m/size]
--test-- "new handle is not affected"                            [is? n/size 8x8]
--rejects-- "released handle after a new allocation"             [cv/imencode %.png m]
recycle
--test-- "released handle stays released after recycle"          [none? m/size]
--test-- "new handle survives recycle"                           [is? n/size 8x8]

--test-- "free returns true for a live handle" [
	m: cv/Matrix 2x2
	is? cv/free m true
]
--test-- "free returns false when already released" [is? cv/free m false]
--test-- "free refuses a foreign handle" [
	h: binary #{}
	any [
		all [error? e: try [cv/free h]  e/id = 'invalid-arg]
		ajoin ["got " mold/flat/part :e 60]
	]
]

;;=============================================================================
group "Invalid arguments"
;;=============================================================================

mx: cv/Matrix 4x4  cv/free mx                  ;; a released matrix
m4: cv/Matrix [4x4 CV_8UC1]
--test-- "released source is invalid-arg"     [is? error-id? [cv/blur mx none 3] 'invalid-arg]
--test-- "released destination is invalid-arg, not replaced" [
	is? error-id? [cv/blur m4 mx 3] 'invalid-arg
]
--test-- "none destination still makes a new matrix" [handle? cv/blur m4 none 3]
--test-- "released kernel is invalid-arg" [
	is? error-id? [cv/dilate m4 none mx -1x-1 1] 'invalid-arg
]
--test-- "released mask is invalid-arg, not ignored" [
	is? error-id? [cv/add/mask m4 m4 none mx] 'invalid-arg
]
--test-- "released mask of bitwise-not" [
	is? error-id? [cv/bitwise-not/mask m4 none mx] 'invalid-arg
]
--test-- "released mask of normalize" [
	is? error-id? [cv/normalize/mask m4 none 0 255 cv/NORM_MINMAX mx] 'invalid-arg
]
--test-- "max with a released destination does not crash" [
	is? error-id? [cv/max m4 m4 mx] 'invalid-arg
]
--test-- "min with a released destination does not crash" [
	is? error-id? [cv/min m4 m4 mx] 'invalid-arg
]
--test-- "cvtColor of a released matrix"  [is? error-id? [cv/cvtColor mx none cv/COLOR_BGR2GRAY] 'invalid-arg]
--test-- "mean of a released matrix"      [is? error-id? [cv/mean mx] 'invalid-arg]
--test-- "minMaxLoc of a released matrix" [is? error-id? [cv/minMaxLoc mx] 'invalid-arg]
--test-- "resize/into a released matrix"  [is? error-id? [cv/resize/into m4 2x2 mx] 'invalid-arg]
--test-- "resize/into a live matrix" [
	d: cv/Matrix [2x2 CV_8UC1]
	r: cv/resize/into m4 2x2 d
	all [r/size = 2x2  d/size = 2x2]
]
--test-- "get-property of a released matrix" [
	is? error-id? [cv/get-property mx cv/MAT_SIZE] 'invalid-arg
]
--test-- "get-property of a foreign handle" [
	is? error-id? [cv/get-property binary #{} cv/MAT_SIZE] 'invalid-arg
]
--test-- "set-property of a matrix"     [is? error-id? [cv/set-property m4 1 1.0] 'invalid-arg]
--test-- "read from a foreign handle"   [is? error-id? [cv/read binary #{}] 'invalid-arg]
--test-- "write to a foreign handle"    [is? error-id? [cv/write binary #{} m4] 'invalid-arg]
--test-- "qrcode-decode of a released matrix" [is? error-id? [cv/qrcode-decode mx] 'invalid-arg]

;;=============================================================================
group "Gabor kernel & Laplacian"
;;=============================================================================

gabor: cv/getGaborKernel 31x31 5.0 0.0 10.0 0.5 0 cv/CV_64F
--test-- "Gabor kernel correct size"  [is? gabor/size 31x31]
--test-- "Gabor kernel type CV_64FC1" [gabor/type = 'CV_64FC1]
--test-- "Laplacian single channel" [
	lap: cv/Laplacian gray none cv/CV_8U 3 1 0
	is? lap/channels 1
]

;;=============================================================================
group "Vectors (element type travels in the value since ABI 1)"
;;=============================================================================

--test-- "CV_8UC1 vector length (100x200x1)" [
	vec8: m2/vector
	all [vector? vec8  20000 = length? vec8]
]
--test-- "CV_32FC3 vector length (50x50x3)" [
	vecf: m3/vector
	all [vector? vecf  7500 = length? vecf]
]
--test-- "CV_32FC3 vector holds decimals" [decimal? first vecf]
--test-- "Matrix from float32 vector is CV_32FC1" [
	fdata: make vector! [decimal! 32 [1.0 2.0 3.0 4.0]]
	mf: cv/Matrix [2x2 :fdata]
	mf/type = 'CV_32FC1
]

--test-- "mat/vector is shaped like the matrix" [
	v: m2/vector                                   ;; 100x200 CV_8UC1
	any [all [v/shaped  v/shape = 100x200]  ajoin ["got " v/shape]]
]
--test-- "mat/vector holds cols * channels values per row" [
	v: m3/vector                                   ;; 50x50 CV_32FC3
	is? v/shape 150x50
]
--test-- "get-property MAT_VECTOR is shaped too" [
	is? select query cv/get-property m3 cv/MAT_VECTOR [shape] 'shape 150x50
]
--test-- "a single-row matrix gives a plain vector" [
	mr1: cv/Matrix [4x1 CV_8UC1 #{01020304}]
	v: mr1/vector
	all [not v/shaped  v == #(uint8! [1 2 3 4])]
]
--test-- "an empty matrix gives an empty vector" [
	me: cv/Matrix 0x0
	all [vector? v: me/vector  0 = length? v]
]
--test-- "mat/vector round-trips through Matrix" [
	v: m2/vector
	back: cv/Matrix [100x200 :v]
	is? back/binary m2/binary
]

;;=============================================================================
group "Video"
;;=============================================================================

--test-- "VideoCapture of a missing file is cannot-open" [
	is? error-id? [cv/VideoCapture %no-such-file.avi] 'cannot-open
]
--test-- "VideoCapture of a missing camera is none" [
	none? cv/VideoCapture 99
]
--test-- "VideoWriter into a missing folder is cannot-open" [
	is? error-id? [cv/VideoWriter %no-such-dir/x.avi 0 25 64x48] 'cannot-open
]

frame: cv/resize mat 64x48
out: cv/VideoWriter %build/test-video.avi 0 24 64x48   ;; 0 = MJPG
--test-- "VideoWriter opens" [handle? out]
if handle? out [
	loop 5 [cv/write out frame]
	--test-- "write of a released matrix is invalid-arg" [
		is? error-id? [cv/write out mx] 'invalid-arg
	]
	cv/free out                                        ;; flushes the file
	--test-- "write to a released writer is invalid-arg" [
		is? error-id? [cv/write out frame] 'invalid-arg
	]
]

cap: cv/VideoCapture %build/test-video.avi
either handle? cap [
	--test-- "capture width"  [is? cap/width 64]
	--test-- "capture height" [is? cap/height 48]
	;; backends derive fps from the AVI header (rate/scale or usec per frame),
	;; so it may come back as e.g. 23.9998 instead of 24.0
	--test-- "capture fps" [
		any [0.01 > abs (cap/fps - 24.0)  ajoin ["got " cap/fps]]
	]
	;; fourcc is backend specific: FFmpeg/MJPEG report the file's codec (MJPG),
	;; AVFoundation reports its decoded output format (BGR3)
	--test-- "capture fourcc is MJPG or BGR3 (RGB32 on MSMF)" [
		any [
			did find [
				0#33524742 ;= BGR3
				0#47504A4D ;= MJPG
			] fourcc: cap/fourcc
			;; MSMF (1400) reports the MF subtype GUID's Data1: 22 = RGB32
			all [1400 = cv/get-property cap cv/CAP_PROP_BACKEND  22 = fourcc]
			ajoin ["got " fourcc]
		]
	]
	--test-- "capture frame count"           [is? cap/frames 5]
	--test-- "capture starts at frame 0"     [is? cap/pos-frame 0.0]
	--test-- "pos-frame advances after read" [
		cv/read cap
		is? cap/pos-frame 1.0
	]
	--test-- "set-property with a decimal value" [
		cv/set-property cap cv/CAP_PROP_POS_FRAMES 3.0
		is? cap/pos-frame 3.0
	]
	--test-- "set-property with an integer value" [
		cv/set-property cap cv/CAP_PROP_POS_FRAMES 2
		is? cap/pos-frame 2.0
	]
	--test-- "read/into a released matrix is invalid-arg" [
		is? error-id? [cv/read/into cap mx] 'invalid-arg
	]
	--test-- "read/into a live matrix" [
		f: cv/Matrix 2x2
		cv/read/into cap f
		is? f/size 64x48
	]
	cv/free cap
	--test-- "read from a released capture is invalid-arg" [
		is? error-id? [cv/read cap] 'invalid-arg
	]
][
	--test-- "VideoCapture opens the written file" [handle? cap]
]

;;=============================================================================
group "imencode / imdecode"
;;=============================================================================

png: cv/imencode %.png mat
--test-- "imencode returns binary"        [binary? png]
--test-- "imencode %.png writes PNG"      [is? copy/part png 4 #{89504E47}]
--test-- "imencode accepts extension without dot" [is? copy/part cv/imencode "png" mat 4 #{89504E47}]
--test-- "imencode accepts codec word"    [is? copy/part cv/imencode 'png mat 4 #{89504E47}]
--test-- "imencode 'jpeg writes JPEG"     [is? copy/part cv/imencode 'jpeg mat 2 #{FFD8}]
--test-- "imencode 'tiff writes TIFF"     [is? copy/part cv/imencode 'tiff mat 4 #{49492A00}]
--test-- "imencode %.webp writes WebP"    [is? copy/part cv/imencode %.webp mat 4 #{52494646}]
--rejects-- "imencode with unknown codec word" [cv/imencode 'xyz mat]
--rejects-- "imencode with unknown format"     [cv/imencode %.xyz mat]

--test-- "imdecode returns cvMat" [
	m: cv/imdecode png
	all [handle? m  m/size = mat/size]
]
--test-- "PNG round trip is lossless"      [mat/binary = m/binary]
--test-- "imdecode/image equals mat/image" [mat/image = cv/imdecode/image png]
--test-- "imdecode honours the binary index" [
	m: cv/imdecode next join #{00} png
	is? m/size mat/size
]
--test-- "imencode from image!" [
	m: cv/imdecode cv/imencode %.png mat/image
	is? m/size mat/size
]
--test-- "imencode uses the quality parameter" [
	jpg-lo: cv/imencode/with %.jpg mat reduce [cv/IMWRITE_JPEG_QUALITY 10]
	jpg-hi: cv/imencode/with %.jpg mat reduce [cv/IMWRITE_JPEG_QUALITY 95]
	(length? jpg-lo) < length? jpg-hi
]
--test-- "16-bit image is scaled to 8 bits" [
	m16: cv/Matrix [4x4 CV_16UC1 #{FFFF}]
	img: cv/imdecode/image cv/imencode %.png m16
	is? first img/1 255
]
--test-- "imdecode of invalid data is bad-media" [
	is? error-id? [cv/imdecode #{0102030405}] 'bad-media
]
--test-- "imdecode of empty data is bad-media" [
	is? error-id? [cv/imdecode #{}] 'bad-media
]

;;=============================================================================
group "Rebol codecs"
;;=============================================================================

foreach name [cv-png cv-jpeg cv-bmp cv-tiff cv-webp][
	--test-- ajoin ["codec registered: " name] compose [object? select system/codecs (to lit-word! name)]
]
--test-- "cv-* codecs take no suffixes"  [not find system/catalog/file-types 'cv-png]
--test-- "cv-* codecs do not identify"   [not function? try [:system/codecs/cv-png/identify]]

bin: encode 'cv-png mat/image
--test-- "encode 'cv-png"                [is? copy/part bin 4 #{89504E47}]
--test-- "decode 'cv-png round trip"     [mat/image = decode 'cv-png bin]
--test-- "encode 'cv-png from cvMat"     [is? copy/part encode 'cv-png mat 4 #{89504E47}]
--test-- "encode/as integer sets the quality" [
	jpg-lo: encode/as 'cv-jpeg mat/image 10
	jpg-hi: encode/as 'cv-jpeg mat/image 95
	(length? jpg-lo) < length? jpg-hi
]
--test-- "encode/as block passes parameters" [
	jpg-blk: encode/as 'cv-jpeg mat/image reduce [cv/IMWRITE_JPEG_QUALITY 10]
	is? length? jpg-blk length? jpg-lo
]
--rejects-- "decode of invalid data" [decode 'cv-png #{00010203}]

;; plain names are registered only where the core has no codec
foreach name [png jpeg bmp tiff webp][
	codec: select system/codecs name
	either all [codec  string? codec/title  find codec/title "(OpenCV)"][
		file: join %build/test-codec. name
		--test-- ajoin ["save via suffix: " name] compose [
			save (file) mat/image
			did exists? (file)
		]
		--test-- ajoin ["encoding? identifies " name] compose [
			(to lit-word! name) = encoding? read (file)
		]
		--test-- ajoin ["load via suffix: " name] compose [
			img: load (file)
			is? img/size mat/size
		]
	][
		--skip-- ajoin ["plain " name " codec (the core has its own)"]
	]
]

;;=============================================================================
group "HighGUI (not part of the static build)"
;;=============================================================================

either static? [
	--test-- "GUI command errors in static build" [
		error? err: try [cv/destroyAllWindows]
	]
	--test-- "error reports missing highgui" [did find form err "no highgui"]
][
	either CI? [
		--skip-- "GUI tests (need a display)"
	][
		cv/namedWindow "test"
		cv/resizeWindow "test" 300x100 
		bar: cv/createTrackbar "bar" "test" 10
		--test-- "createTrackbar returns a handle" [handle? bar]
		--test-- "trackbar position round trip" [
			cv/setTrackbarPos bar 3
			is? cv/getTrackbarPos bar 3
		]
		--test-- "freed trackbar is invalid-arg" [
			cv/free bar
			is? error-id? [cv/getTrackbarPos bar] 'invalid-arg
		]
		--test-- "setTrackbarPos of a freed trackbar is invalid-arg" [
			is? error-id? [cv/setTrackbarPos bar 1] 'invalid-arg
		]
		--test-- "imshow of a released matrix is invalid-arg" [
			is? error-id? [cv/imshow/name mx "test"] 'invalid-arg
		]
		--test-- "imshow of an empty matrix is invalid-arg" [
			is? error-id? [cv/imshow/name cv/Matrix 0x0 "test"] 'invalid-arg
		]
		--test-- "trackbar keeps working after another one is freed" [
			b1: cv/createTrackbar "b1" "test" 10
			b2: cv/createTrackbar "b2" "test" 5
			cv/free b2
			cv/setTrackbarPos b1 4
			is? cv/getTrackbarPos b1 4
		]

		cb: object [on-mouse: func [event x y flags][]]
		--test-- "setMouseCallback returns a handle" [
			mh: cv/setMouseCallback "test" cb 'on-mouse
			all [handle? mh  integer? mh/x  pair? mh/pos]
		]
		--test-- "setMouseCallback with none removes the callback" [
			unset? cv/setMouseCallback "test" cb none
		]

		cbok: object [pos: none  on-bar: func [p][pos: p]]
		bo: cv/createTrackbar/with "bo" "test" 10 cbok 'on-bar
		--test-- "a trackbar callback gets the position" [
			cv/setTrackbarPos bo 7
			is? cbok/pos 7
		]
		cbx: object [on-bar: func [p][if p = 5 [1 / 0]]]
		bx: cv/createTrackbar/with "bx" "test" 10 cbx 'on-bar
		--test-- "an error in a trackbar callback is raised" [
			is? error-id? [cv/setTrackbarPos bx 5] 'zero-divide
		]
		--test-- "the next call is not affected" [
			cv/setTrackbarPos bx 3
			is? cv/getTrackbarPos bx 3
		]

		cbn: object [on-mouse: func [type x y flags][]]
		--test-- "setMouseCallback on a closed window is an error, not a crash" [
			cv/namedWindow "gone"
			cv/destroyWindow "gone"
			cv/waitKey 1
			error? try [cv/setMouseCallback "gone" cbn 'on-mouse]
		]
		--test-- "a trackbar of a closed window does not crash" [
			cv/namedWindow "gone2"
			bg: cv/createTrackbar "bg" "gone2" 10
			cv/destroyWindow "gone2"
			cv/waitKey 1
			r: try [cv/getTrackbarPos bg]
			any [error? r  integer? r]
		]
		--test-- "moving a closed window does not crash" [
			r: try [cv/moveWindow "gone" 10x10]
			any [error? r  unset? :r]
		]

		cv/destroyAllWindows
	]
]

summary
