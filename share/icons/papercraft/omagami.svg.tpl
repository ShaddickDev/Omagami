<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <title>Omagami</title>
  <desc>The Omagami mark in papercraft: a folded diamond of dark paper, a white beam folding in from the left and a spectrum of paper bands fanning out over the right pavilion, with a hard drop shadow.</desc>
  <defs>
    <clipPath id="diamondClip">
      <polygon points="122,78 390,78 472,202 256,456 40,202"/>
    </clipPath>
  </defs>
  <g transform="translate(256 256) scale(0.857142857) translate(-256 -256)">
    <!-- Hard papercraft drop shadow -->
    <polygon points="122,94 390,94 472,218 256,472 40,218" fill="{{ icon_shadow }}"/>

    <!-- The beam before the stone -->
    <polygon points="0,180 40,160 40,174 0,194" fill="{{ icon_paper }}"/>

    <g clip-path="url(#diamondClip)">
      <!-- Dark glass, its folded facets catching the light -->
      <polygon points="122,78 390,78 472,202 256,456 40,202" fill="{{ icon_contrast }}"/>
      <polygon points="122,78 196,78 164,202" fill="{{ icon_paper }}" fill-opacity="0.20"/>
      <polygon points="122,78 164,202 40,202" fill="{{ icon_paper }}" fill-opacity="0.12"/>
      <polygon points="196,78 316,78 256,144" fill="{{ icon_paper }}" fill-opacity="0.24"/>
      <polygon points="196,78 256,144 164,202" fill="{{ icon_paper }}" fill-opacity="0.14"/>
      <polygon points="316,78 348,202 256,144" fill="{{ icon_paper }}" fill-opacity="0.08"/>
      <polygon points="256,144 348,202 164,202" fill="{{ icon_paper }}" fill-opacity="0.10"/>
      <polygon points="316,78 390,78 348,202" fill="{{ icon_paper }}" fill-opacity="0.12"/>
      <polygon points="390,78 472,202 348,202" fill="{{ icon_paper }}" fill-opacity="0.05"/>
      <polygon points="40,202 164,202 128,304" fill="{{ icon_paper }}" fill-opacity="0.08"/>
      <polygon points="40,202 128,304 256,456" fill="{{ icon_paper }}" fill-opacity="0.03"/>
      <polygon points="164,202 256,312 128,304" fill="{{ icon_paper }}" fill-opacity="0.06"/>
      <polygon points="128,304 256,312 256,456" fill="{{ icon_paper }}" fill-opacity="0.02"/>
      <polygon points="164,202 348,202 256,312" fill="{{ icon_paper }}" fill-opacity="0.05"/>
      <polygon points="348,202 384,304 256,312" fill="{{ icon_paper }}" fill-opacity="0.03"/>
      <polygon points="256,312 384,304 256,456" fill="{{ icon_paper }}" fill-opacity="0.02"/>
      <polygon points="348,202 472,202 384,304" fill="{{ icon_paper }}" fill-opacity="0.04"/>
      <polygon points="384,304 472,202 256,456" fill="{{ icon_paper }}" fill-opacity="0.02"/>

      <!-- The spectrum, fanning from the heart down the right pavilion -->
      <polygon points="230,232 462,227 438,256" fill="{{ icon_red }}"/>
      <polygon points="230,232 438,256 413,285" fill="{{ icon_orange }}"/>
      <polygon points="230,232 413,285 389,314" fill="{{ yellow }}"/>
      <polygon points="230,232 389,314 364,343" fill="{{ green }}"/>
      <polygon points="230,232 364,343 340,371" fill="{{ blue }}"/>
      <polygon points="230,232 340,371 316,400" fill="{{ magenta }}"/>

      <!-- The beam through the stone -->
      <polygon points="36,160 230,226 230,238 36,174" fill="{{ icon_paper }}"/>
    </g>

    <!-- Origami fold creases -->
    <g fill="none" stroke="{{ icon_paper }}" stroke-width="5" stroke-linejoin="round" stroke-linecap="round" opacity=".32">
      <line x1="40" y1="202" x2="472" y2="202"/>
      <polyline points="122,78 164,202 128,304 256,456"/>
      <polyline points="196,78 164,202 256,312 348,202 316,78"/>
      <polyline points="196,78 256,144 316,78"/>
      <line x1="256" y1="144" x2="164" y2="202"/>
      <line x1="256" y1="144" x2="348" y2="202"/>
      <polyline points="390,78 348,202 384,304 256,456"/>
      <line x1="128" y1="304" x2="256" y2="312"/>
      <line x1="256" y1="312" x2="384" y2="304"/>
      <line x1="256" y1="312" x2="256" y2="456"/>
    </g>

    <!-- Crisp outer contour -->
    <polygon points="122,78 390,78 472,202 256,456 40,202"
             fill="none" stroke="{{ icon_paper }}" stroke-width="11" stroke-linejoin="round" stroke-linecap="round"/>

    <!-- 4-point glint where the light meets the heart -->
    <polygon points="230,188 240,222 274,232 240,242 230,276 220,242 186,232 220,222"
             fill="{{ icon_paper }}"/>
  </g>
</svg>
