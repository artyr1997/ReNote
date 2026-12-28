# ReNote (Swift)

ReNote rewritten as a native Mac app (AppKit, no web view). Notes in four spaces (Feel, Body, Mind, Soul), a
space the app's page (no home page); new notes made right in the space shown, favourites (⌘K), highlights (⌘B)
in the text (drawings made before are still shown, only to look at). It keeps its notes in the same file as
before (`~/Library/Application Support/com.artursavytskyi.renote/renote.sqlite`) and talks to ReDesk the same way.

    ./build.sh            # build/ReNote.app
    ./build.sh --install  # into /Applications/ReSpace
    build/ReNote.app/Contents/MacOS/ReNote --render <dir>   # the pages as pictures, from made-up notes
