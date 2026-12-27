// Draws through Direct3D 11 in a real window and checks the pixels that come back.
// Usage: d3d11probe.exe <report path>
// Build: x86_64-w64-mingw32-g++ -O2 -static -mwindows d3d11probe.cpp -o d3d11probe.exe -ld3d11 -ldxgi -ld3dcompiler -luuid
#include <windows.h>
#include <d3d11.h>
#include <dxgi.h>
#include <d3dcompiler.h>
#include <stdio.h>

static FILE* out;
static int fail(const char* step, HRESULT hr) { fprintf(out, "FAIL %s 0x%08lx\n", step, (unsigned long)hr); fclose(out); return 1; }

int main(int argc, char** argv) {
    out = fopen(argc > 1 ? argv[1] : "probe.txt", "w");
    if (!out) return 2;
    WNDCLASSA wc = {}; wc.lpfnWndProc = DefWindowProcA; wc.hInstance = GetModuleHandleA(0); wc.lpszClassName = "probe";
    RegisterClassA(&wc);
    HWND wnd = CreateWindowA("probe", "Direct3D 11 check", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 100, 100, 640, 480, 0, 0, wc.hInstance, 0);
    DXGI_SWAP_CHAIN_DESC sd = {};
    sd.BufferCount = 2; sd.BufferDesc.Width = 640; sd.BufferDesc.Height = 480; sd.BufferDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    sd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT; sd.OutputWindow = wnd; sd.SampleDesc.Count = 1; sd.Windowed = TRUE;
    ID3D11Device* dev; ID3D11DeviceContext* ctx; IDXGISwapChain* sc; D3D_FEATURE_LEVEL fl;
    HRESULT hr = D3D11CreateDeviceAndSwapChain(0, D3D_DRIVER_TYPE_HARDWARE, 0, 0, 0, 0, D3D11_SDK_VERSION, &sd, &sc, &dev, &fl, &ctx);
    if (FAILED(hr)) return fail("device", hr);
    IDXGIDevice* dd; IDXGIAdapter* ad; DXGI_ADAPTER_DESC desc = {};
    dev->QueryInterface(__uuidof(IDXGIDevice), (void**)&dd); dd->GetAdapter(&ad); ad->GetDesc(&desc);
    fprintf(out, "adapter %ls\nfeature level %x\n", desc.Description, fl);
    char mod[MAX_PATH]; GetModuleFileNameA(GetModuleHandleA("d3d11.dll"), mod, MAX_PATH); fprintf(out, "d3d11 %s\n", mod);

    const char* src = "float4 vs(uint i:SV_VertexID):SV_Position{return float4(i==2?3:-1,i==1?3:-1,0,1);} float4 ps():SV_Target{return float4(1,0.5,0,1);}";
    ID3DBlob *vb, *pb, *err;
    if (FAILED(hr = D3DCompile(src, strlen(src), 0, 0, 0, "vs", "vs_5_0", 0, 0, &vb, &err))) return fail("compile vs", hr);
    if (FAILED(hr = D3DCompile(src, strlen(src), 0, 0, 0, "ps", "ps_5_0", 0, 0, &pb, &err))) return fail("compile ps", hr);
    ID3D11VertexShader* vs; ID3D11PixelShader* ps;
    if (FAILED(hr = dev->CreateVertexShader(vb->GetBufferPointer(), vb->GetBufferSize(), 0, &vs))) return fail("vs", hr);
    if (FAILED(hr = dev->CreatePixelShader(pb->GetBufferPointer(), pb->GetBufferSize(), 0, &ps))) return fail("ps", hr);
    ID3D11Texture2D* back; sc->GetBuffer(0, __uuidof(ID3D11Texture2D), (void**)&back);
    ID3D11RenderTargetView* rtv; dev->CreateRenderTargetView(back, 0, &rtv);
    D3D11_VIEWPORT vp = {0, 0, 640, 480, 0, 1};
    LARGE_INTEGER f, a, b; QueryPerformanceFrequency(&f); QueryPerformanceCounter(&a);
    int frames = 120;
    D3D11_TEXTURE2D_DESC td; back->GetDesc(&td); td.Usage = D3D11_USAGE_STAGING; td.BindFlags = 0; td.CPUAccessFlags = D3D11_CPU_ACCESS_READ; td.MiscFlags = 0;
    ID3D11Texture2D* st; if (FAILED(hr = dev->CreateTexture2D(&td, 0, &st))) return fail("staging", hr);
    for (int i = 0; i < frames; i++) {
        MSG m; while (PeekMessageA(&m, 0, 0, 0, PM_REMOVE)) DispatchMessageA(&m);
        ctx->OMSetRenderTargets(1, &rtv, 0); ctx->RSSetViewports(1, &vp);
        ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        ctx->VSSetShader(vs, 0, 0); ctx->PSSetShader(ps, 0, 0); ctx->Draw(3, 0);
        if (i == frames - 1) ctx->CopyResource(st, back);
        if (FAILED(hr = sc->Present(0, 0))) return fail("present", hr);
    }
    D3D11_MAPPED_SUBRESOURCE ms; if (FAILED(hr = ctx->Map(st, 0, D3D11_MAP_READ, 0, &ms))) return fail("map", hr);
    unsigned char* p = (unsigned char*)ms.pData + ms.RowPitch * 240 + 320 * 4;
    QueryPerformanceCounter(&b);
    fprintf(out, "pixel %d %d %d\n%d frames in %.0f ms\n", p[0], p[1], p[2], frames, (b.QuadPart - a.QuadPart) * 1000.0 / f.QuadPart);
    bool ok = p[0] > 250 && p[1] > 120 && p[1] < 135 && p[2] < 5;
    fprintf(out, ok ? "OK\n" : "FAIL pixels\n"); fclose(out);
    return ok ? 0 : 1;
}
