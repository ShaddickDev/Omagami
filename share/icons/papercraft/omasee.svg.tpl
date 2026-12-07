<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <title>OmaSee</title>
  <desc>A stylized eye seen from the front: a pale almond frame with a dark outline, an iris in the main color gradient, and a dark pupil holding a three-pane window layout in the highlight color, each piece with a hard shadow.</desc>
  <defs>
    <linearGradient id="main" x1="0" y1="0" x2="1" y2="1">
      <stop stop-color="{{ icon_main }}"/>
      <stop offset="1" stop-color="{{ icon_main_end }}"/>
    </linearGradient>
  </defs>
  <g transform="translate(256 256) scale(1.16) translate(-256 -256)">
    <!-- Eye silhouette with hard shadow -->
    <path d="M58 256C114 146 196 116 256 116C316 116 398 146 454 256C398 366 316 396 256 396C196 396 114 366 58 256Z" fill="{{ icon_shadow }}" transform="translate(0 11)"/>
    <path d="M58 256C114 146 196 116 256 116C316 116 398 146 454 256C398 366 316 396 256 396C196 396 114 366 58 256Z" fill="{{ icon_paper }}" stroke="{{ icon_body }}" stroke-width="18" stroke-linejoin="round"/>

    <!-- Iris in main accent gradient -->
    <circle cx="256" cy="256" r="102" fill="{{ icon_shadow }}" transform="translate(0 7)"/>
    <circle cx="256" cy="256" r="102" fill="url(#main)"/>

    <!-- Dark pupil framing a 3-pane snap grid -->
    <circle cx="256" cy="256" r="60" fill="{{ icon_body }}" stroke="{{ icon_edge }}" stroke-width="3"/>
    <rect x="224" y="226" width="28" height="60" rx="6" fill="{{ icon_mark }}"/>
    <rect x="260" y="226" width="28" height="26" rx="6" fill="{{ icon_paper }}" opacity=".92"/>
    <rect x="260" y="260" width="28" height="26" rx="6" fill="{{ icon_mark }}" opacity=".85"/>

    <!-- Specular catchlight -->
    <circle cx="308" cy="204" r="16" fill="{{ icon_paper }}" opacity=".9"/>
  </g>
</svg>
