// Read lossless browser screenshots without adding a package dependency.
const zlib=require('node:zlib'),assert=require('node:assert/strict');
exports.greenTextPixels=(png,box)=>{
 assert(png.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])));let width,height,channels;const compressed=[];
 for(let at=8;at<png.length;){const length=png.readUInt32BE(at),kind=png.toString('ascii',at+4,at+8),bytes=png.subarray(at+8,at+8+length);if(kind==='IHDR'){width=bytes.readUInt32BE();height=bytes.readUInt32BE(4);assert.equal(bytes[8],8);channels=bytes[9]===6?4:bytes[9]===2?3:null;assert(channels,'Only RGB/RGBA screenshots are supported');assert.equal(bytes[12],0);}if(kind==='IDAT')compressed.push(bytes);at+=length+12;}
 const raw=zlib.inflateSync(Buffer.concat(compressed)),stride=width*channels,rows=[];let offset=0;
 const paeth=(a,b,c)=>{const p=a+b-c,pa=Math.abs(p-a),pb=Math.abs(p-b),pc=Math.abs(p-c);return pa<=pb&&pa<=pc?a:pb<=pc?b:c;};
 for(let y=0;y<height;y++){const filter=raw[offset++],row=Buffer.from(raw.subarray(offset,offset+stride)),previous=rows.at(-1);offset+=stride;for(let i=0;i<stride;i++){const a=i>=channels?row[i-channels]:0,b=previous?.[i]??0,c=i>=channels?(previous?.[i-channels]??0):0;row[i]=(row[i]+(filter===0?0:filter===1?a:filter===2?b:filter===3?Math.floor((a+b)/2):filter===4?paeth(a,b,c):assert.fail('Invalid PNG filter')))&255;}rows.push(row);}
 let count=0,red=0,green=0,blue=0;for(let y=Math.max(0,Math.floor(box.y));y<Math.min(height,Math.ceil(box.y+box.height));y++)for(let x=Math.max(0,Math.floor(box.x));x<Math.min(width,Math.ceil(box.x+box.width));x++){const i=x*channels,r=rows[y][i],g=rows[y][i+1],b=rows[y][i+2];if(g>=130&&g-r>=15&&g-b>=20){count++;red+=r;green+=g;blue+=b;}}
 return {count,meanRGB:count?[red/count,green/count,blue/count]:null,box,width,height};
};
