<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <title>Omagami</title>
  <desc>A side-view iridescent origami prism diamond with folded triangular crown and pavilion creases, a diagonal glossy reflection sheen, and a crisp four-point star catchlight, cast with a hard papercraft drop shadow.</desc>
  <defs>
    <clipPath id="diamondClip">
      <polygon points="122,78 390,78 472,202 256,456 40,202"/>
    </clipPath>
    <linearGradient id="main" x1="0" y1="0" x2="1" y2="1">
      <stop stop-color="{{ icon_main }}"/>
      <stop offset="1" stop-color="{{ icon_main_end }}"/>
    </linearGradient>
    <linearGradient id="iridBlend" x1="0" y1="0" x2="1" y2="1">
      <stop stop-color="{{ icon_mark }}"/>
      <stop offset="0.55" stop-color="{{ icon_main }}"/>
      <stop offset="1" stop-color="{{ icon_paper }}"/>
    </linearGradient>
    <linearGradient id="mirrorSheen" x1="0" y1="0" x2="1" y2="0.7">
      <stop offset="0" stop-color="{{ icon_paper }}" stop-opacity="0"/>
      <stop offset="0.46" stop-color="{{ icon_paper }}" stop-opacity=".62"/>
      <stop offset="0.62" stop-color="{{ icon_paper }}" stop-opacity="0"/>
      <stop offset="1" stop-color="{{ icon_paper }}" stop-opacity="0"/>
    </linearGradient>
  </defs>
  <g transform="translate(256 256) scale(0.857142857) translate(-256 -256)">
    <!-- Hard papercraft drop shadow -->
    <polygon points="122,94 390,94 472,218 256,472 40,218" fill="{{ icon_shadow }}"/>

    <!-- Folded origami triangular prism facets -->
    <g clip-path="url(#diamondClip)">
      <polygon points="122,78 196,78 164,202" fill="{{ icon_paper }}"/>
      <polygon points="122,78 164,202 40,202" fill="url(#main)"/>
      <polygon points="196,78 316,78 256,144" fill="{{ icon_paper }}"/>
      <polygon points="196,78 256,144 164,202" fill="{{ icon_mark }}"/>
      <polygon points="316,78 348,202 256,144" fill="url(#iridBlend)"/>
      <polygon points="256,144 348,202 164,202" fill="url(#main)"/>
      <polygon points="316,78 390,78 348,202" fill="{{ icon_mark }}"/>
      <polygon points="390,78 472,202 348,202" fill="{{ icon_main_end }}"/>

      <polygon points="40,202 164,202 128,304" fill="url(#main)"/>
      <polygon points="40,202 128,304 256,456" fill="{{ icon_body }}"/>
      <polygon points="164,202 256,312 128,304" fill="{{ icon_paper }}"/>
      <polygon points="128,304 256,312 256,456" fill="{{ icon_main_end }}"/>

      <polygon points="164,202 348,202 256,312" fill="url(#iridBlend)"/>
      <polygon points="348,202 384,304 256,312" fill="{{ icon_mark }}"/>
      <polygon points="256,312 384,304 256,456" fill="url(#main)"/>

      <polygon points="348,202 472,202 384,304" fill="{{ icon_main_end }}"/>
      <polygon points="384,304 472,202 256,456" fill="{{ icon_body }}"/>

      <rect x="20" y="60" width="472" height="410" fill="url(#mirrorSheen)"/>
    </g>

    <!-- Crisp origami fold creases -->
    <g fill="none" stroke="{{ icon_paper }}" stroke-width="5.5" stroke-linejoin="round" stroke-linecap="round" opacity=".75">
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
             fill="none" stroke="{{ icon_body }}" stroke-width="11" stroke-linejoin="round" stroke-linecap="round"/>

    <!-- 4-point specular reflection glint -->
    <polygon points="164,158 174,192 208,202 174,212 164,246 154,212 120,202 154,192"
             fill="{{ icon_paper }}"/>
  </g>
</svg>
