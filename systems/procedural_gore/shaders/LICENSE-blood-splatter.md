# Blood Splatter Decal Shader license

The shader in `blood_splatter.gdshader` is adapted from **Blood Splatter Decal Shader** by
**gennai** (https://gennai.itch.io), published on Godot Shaders.

- Source: https://godotshaders.com/shader/blood-splatter-decal-shader
- Copyright (c) 2026 gennai
- License: MIT

Local changes: an `opacity` uniform was added so the decal manager can fade out the oldest
splatters before freeing them, and the fresh/dry specular and roughness were tuned down so a
flat pool does not produce a mirror-white hotspot under a ceiling light.

## MIT License

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
