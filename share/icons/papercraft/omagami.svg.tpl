<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <title>Omagami</title>
  <desc>A folded paper origami crane soaring to the right: crisp triangular facets in pale paper, the main accent gradient, dark ink creases, and a highlight gold wing crease and beak, cast with a hard papercraft drop shadow.</desc>
  <defs>
    <linearGradient id="main" x1="0" y1="0" x2="1" y2="1">
      <stop stop-color="{{ icon_main }}"/>
      <stop offset="1" stop-color="{{ icon_main_end }}"/>
    </linearGradient>
  </defs>
  <g transform="translate(0 6)">
    <!-- Hard papercraft drop shadow -->
    <g transform="translate(0 13)" fill="{{ icon_shadow }}">
      <polygon points="56,198 176,264 150,334"/>
      <polygon points="176,264 134,82 276,210"/>
      <polygon points="240,294 276,210 388,80 342,262"/>
      <polygon points="150,334 240,294 342,262 272,424"/>
      <polygon points="342,262 406,158 424,206 322,318"/>
      <polygon points="406,158 468,194 424,206"/>
    </g>

    <!-- Folded paper origami facets -->
    <g stroke="{{ icon_body }}" stroke-width="12" stroke-linejoin="round" stroke-linecap="round">
      <polygon points="56,198 176,264 240,294 150,334" fill="url(#main)"/>
      <polygon points="176,264 134,82 276,210 240,294" fill="{{ icon_paper }}"/>
      <polygon points="240,294 276,210 388,80 342,262" fill="url(#main)"/>
      <polygon points="276,210 388,80 326,232" fill="{{ icon_mark }}"/>
      <polygon points="342,262 406,158 424,206 322,318" fill="{{ icon_paper }}"/>
      <polygon points="150,334 240,294 272,424" fill="{{ icon_body }}"/>
      <polygon points="240,294 342,262 272,424" fill="{{ icon_paper }}"/>
      <polygon points="406,158 468,194 424,206" fill="{{ icon_mark }}"/>
    </g>
  </g>
</svg>
