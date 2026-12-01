import{y as e}from"./index-C7W26WUu.js";import{l as g}from"./Geist-D1Z_Av5I.js";import{c as x}from"./snapcn-remotion-Bpg4y98l.js";import{m as k}from"./color-eOwqtwK9.js";import{u as m}from"./theme-BrbYWkz1.js";import"./index-BaFpIp0v.js";import{e as S}from"./motion-DgZd-SWg.js";import{a as v}from"./timeline-9-3E3dgK.js";import"./ABeeZee-zf0hehwd-DQCfDa4J.js";const y=60;function r({width:t=120,height:o=16,radius:n=6,speed:s=1,baseColor:i,highlightColor:a,flexShrink:c,className:d}){const u=m(),l=i??u.muted,h=a??k(l,u.foreground,.13),f=100-x()*s%y/y*200;return e.jsx("div",{className:d,style:{width:t,height:o,flexShrink:c,borderRadius:n,background:`linear-gradient(90deg, ${l} 20%, ${h} 50%, ${l} 80%)`,backgroundSize:"200% 100%",backgroundPosition:`${f}% 0`}})}g("normal",{weights:["400","500","600","700","800"],subsets:["latin"],ignoreTooManyRequestsWarning:!0});function p(t){return t==="loaded"?{skeletonOpacity:0,contentOpacity:1}:{skeletonOpacity:1,contentOpacity:0}}function j({layout:t,speed:o,baseColor:n}){const s={speed:o,baseColor:n};return t==="card"?e.jsxs("div",{style:{display:"flex",gap:14,alignItems:"center"},children:[e.jsx(r,{width:48,height:48,radius:24,flexShrink:0,...s}),e.jsxs("div",{style:{display:"flex",flexDirection:"column",gap:10},children:[e.jsx(r,{width:180,height:14,...s}),e.jsx(r,{width:120,height:14,...s})]})]}):e.jsxs("div",{style:{display:"flex",flexDirection:"column",gap:10},children:[e.jsx(r,{width:260,height:14,...s}),e.jsx(r,{width:240,height:14,...s}),e.jsx(r,{width:160,height:14,...s})]})}function b({state:t="loading",style:o,children:n,placeholder:s,layout:i="lines",speed:a,theme:c,className:d}){const u=m(c,"light"),l=o??p(t),h=s??e.jsx(j,{layout:i,speed:a,baseColor:u.muted});return e.jsxs("div",{className:d,style:{position:"relative",display:"inline-block",fontFamily:"Geist, -apple-system, BlinkMacSystemFont, sans-serif"},children:[e.jsx("div",{style:{opacity:l.contentOpacity},children:n}),e.jsx("div",{style:{position:"absolute",inset:0,opacity:l.skeletonOpacity,pointerEvents:"none"},children:h})]})}const w=12;function O(t,o,n){return{skeletonOpacity:t.skeletonOpacity+(o.skeletonOpacity-t.skeletonOpacity)*n,contentOpacity:t.contentOpacity+(o.contentOpacity-t.contentOpacity)*n}}function R(t,o={}){const{speed:n=1,defaultDuration:s=w}=o,{from:i,to:a,progress:c}=v(t,"loading",n,s),d=S.out(c);return O(p(i),p(a),d)}const z=["layout"],B=(t={})=>{const o=R([{at:180,state:"loaded",duration:16}]);return e.jsx("div",{style:{position:"absolute",inset:0,display:"flex",alignItems:"center",justifyContent:"center"},children:e.jsx(b,{style:o,layout:t.layout??"card",children:e.jsxs("div",{style:{display:"flex",gap:14,alignItems:"center"},children:[e.jsx("div",{style:{width:48,height:48,borderRadius:24,background:"oklch(0.92 0 0)",flexShrink:0}}),e.jsxs("div",{style:{display:"flex",flexDirection:"column",gap:6},children:[e.jsx("div",{style:{width:180,height:14,borderRadius:6,background:"oklch(0.85 0 0)"}}),e.jsx("div",{style:{width:120,height:14,borderRadius:6,background:"oklch(0.9 0 0)"}})]})]})})})},U=(t={})=>{const o=t.layout,n=[];return o!==void 0&&o!=="card"&&n.push(`layout="${o}"`),`import { Skeleton } from "../remocn-ui/skeleton/index";
import { useSkeletonTransition } from "../remocn-ui/skeleton/use-skeleton-transition";

export const Scene = () => {
  // Shimmer for ~3 full sweep cycles (180 frames) as if waiting on data, then
  // crossfade to real content.
  const skeletonStyle = useSkeletonTransition([
    { at: 180, state: "loaded", duration: 16 },
  ]);

  return (
    <div
      style={{
        position: "absolute",
        inset: 0,
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
      }}
    >
      <Skeleton${n.length?`
        ${n.join(`
        `)}
        `:""}style={skeletonStyle}>
        {/* Real content — defines the box size; revealed on crossfade. */}
        <div style={{ display: "flex", gap: 14, alignItems: "center" }}>
          <div
            style={{
              width: 48,
              height: 48,
              borderRadius: 24,
              background: "oklch(0.92 0 0)",
              flexShrink: 0,
            }}
          />
          <div style={{ display: "flex", flexDirection: "column", gap: 6 }}>
            <div
              style={{
                width: 180,
                height: 14,
                borderRadius: 6,
                background: "oklch(0.85 0 0)",
              }}
            />
            <div
              style={{
                width: 120,
                height: 14,
                borderRadius: 6,
                background: "oklch(0.9 0 0)",
              }}
            />
          </div>
        </div>
      </Skeleton>
    </div>
  );
};`};export{B as SkeletonExampleScene,U as skeletonExampleCode,z as skeletonExampleControls};
