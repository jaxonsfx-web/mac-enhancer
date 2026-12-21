# Neural rendering engine attribution

NeuralEnhancer integrates the MLX-DLSS Swift package from:
https://github.com/iamwavecut/MLX-DLSS

Pinned revision: 0ca2dea
License: Apache-2.0
The upstream LICENSE and NOTICE are available in the package checkout.

The upstream implementation is experimental and is not an official NVIDIA or Apple product. DLSS is a trademark of NVIDIA. NeuralEnhancer is not affiliated with NVIDIA.

Model weights and NVIDIA runtime libraries are not included in this repository. The model preparation script treats a user-supplied nvngx_dlssnr.dll as data for offline weight extraction; it does not execute the DLL. The resulting model remains local in Models/ and must not be committed or redistributed without checking the applicable rights.
