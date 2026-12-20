import { Attachment } from '../../api/model/postList'
import { AppThemeColor } from '../theme/basic/basic'
import { colorizeReplyRedirect, convXML, convXMLOptions, fixUnmatchedTags, unescapeHtmlToXml } from '../XmlParser'
import { Stack as Stack_t } from '@kit.ArkTS'
import { smilyPathOf } from '../../api/base'
import { mapColors } from '../HTMLColorMap'
import { LengthUnit } from '@kit.ArkUI'
import { ImageContainer } from './ImageContainer'
import { GridImage, PostImageGrid } from './PostImageGrid'
import { ImageSmily } from './ImageSmily'
import { blockKeywordList } from '../dataStore/BlockKeyword'
import { FontSize, FontSizeEnum } from '../fontSize/FontSizeEnum'
import { FontSizeIndex, FontSizeOverride } from '../../config/v1/default'
import { CopyText } from '../ShareKit'
import { adjustTextColorForDarkMode } from '../Colorjs'
import { ThreadPostAttachmentItem } from './ThreadPostAttachmentItem'
import { CODE_BG } from '../ThreadPostContentSerializer'

enum XMLNodeType {
  element = 'element',
  text = 'text',
}

export enum UINodeName {
  Root = 'root',
  Br = 'br',
  Img = 'img',
  Div = 'div',
  A = 'a',
  P = 'p',
  Font = 'font',
  Text = 'text',
  Em = 'em',
  ImgSmily = 'imgface',
  Strong = 'strong',
  I = "i",
  U = 'u',
  IEdit = 'iedit',
  Strike = 'strike',
  Quote = 'blockquote',
  Ul = 'ul',
  Ol = 'ol',
  Li = 'li',
  Code = 'code',
  Table = 'table',
  Tr = 'tr',
  Td = 'td',
  Attach = 'attach'
}


const UINodeParentType: Record<string, UINodeName.Div | UINodeName.Text> = {
  [UINodeName.Img]: UINodeName.Div,
  [UINodeName.IEdit]: UINodeName.Div,
  [UINodeName.Attach]: UINodeName.Div,
  [UINodeName.Br]: UINodeName.Text,
  [UINodeName.ImgSmily]: UINodeName.Text,
  [UINodeName.Text]: UINodeName.Text,
}

interface TextNode {
  type: XMLNodeType.text
  text: string
}

interface ElementNode {
  type: XMLNodeType.element
  name: string | UINodeName
  attributes?: Record<string, string>
  elements?: (ElementNode | TextNode)[]
}

interface XMLParsed {
  elements: (TextNode | ElementNode)[]
}

function trimBr(root: TextNode | ElementNode) {
  if (root.type == XMLNodeType.element && root.elements) {
    for (let i = root.elements.length - 1; i >= 0; i--) {
      const node = root.elements[i]
      if (node.type == XMLNodeType.element) {
        if (node.name == UINodeName.Br) {
          root.elements.splice(i, 1)
        } else {
          break
        }
      } else {
        break
      }
    }
  }
}

export interface PostToParse {
  message: string,
  attachments?: Record<string, Attachment>
}

function getRootNodeFromXML(xml: string) {
  try {
    const xmlObject = convXML.convertToJSObject(xml, convXMLOptions) as XMLParsed
    const rootNode = xmlObject.elements[0]
    trimBr(rootNode)
    return rootNode
  } catch (err) {
    return null
  }
}

export function parseXML(input: PostToParse[]): XMLParsed[] {
  return input.map((p): (TextNode | ElementNode) => {
    let xmlWrapped = ''
    const attachRegex = /\[attach\](\d{1,10})\[\/attach\]/g
    if (p.message !== undefined) {
      xmlWrapped = `<root>${unescapeHtmlToXml(p.message).replace(attachRegex, '<attach>$1</attach>')}</root>`
    }
    let blankNode: ElementNode = {
      type: XMLNodeType.element,
      name: UINodeName.Div,
      elements: [{
        type: XMLNodeType.element,
        name: UINodeName.I,
        attributes: { 'class': 'pstatus' },
        elements: [{
          type: XMLNodeType.text,
          text: '未正确渲染的回帖'
        }]
      }, {
        type: XMLNodeType.text,
        text: xmlWrapped
      }]
    }
    if (p.message === undefined) {
      return blankNode
    }

    if (blockKeywordList.some(regex => regex.test(xmlWrapped))) {
      xmlWrapped = '<root>[关键词屏蔽]</root>'
    }

    xmlWrapped = colorizeReplyRedirect(xmlWrapped)
    let rootNode = getRootNodeFromXML(xmlWrapped)
    if (rootNode == null) {
      rootNode = getRootNodeFromXML(fixUnmatchedTags(xmlWrapped))
    }
    if (rootNode == null) {
      return blankNode
    }
    return rootNode
  }) as XMLParsed[]
}

interface TextStyleControl {
  color?: ResourceColor
  weight?: FontWeight
  italic?: FontStyle
  underline?: boolean
  strike?: boolean
  href?: string
  fontSize?: number
  fontSizeStyle?: number
  fontFamily?: string
  backgroundColor?: ResourceColor
}

interface ThreadPostUINodeRenderParam {
  uiRoot: UIRootNode
  appTheme: AppThemeColor
  fontSize: FontSizeIndex
  fontSizeOverride: FontSizeOverride
  copyOption: CopyOptions
  onLinkClick: (href: string) => void
  onImgClick: (url: string, index: number) => void
  getAttachInfo: (aid: string) => Attachment | undefined
  lineSpace: number
  lazyLoadImage: boolean
  imageWaterfallColumns: number
  imageRun?: GridImage[]
  adjustColorForDarkMode: boolean
  contentTextColor: ResourceColor
  ignorePostColor: boolean
}


class TextStyle {
  private static styleStack: Stack_t<TextStyleControl> = new Stack_t()
  static {
    TextStyle.styleStack.push({})
  }
  private static combineStyle(target: TextStyleControl, src: TextStyleControl): void {
    target.color = src.color !== undefined ? src.color : target.color
    target.weight = src.weight !== undefined ? src.weight : target.weight
    target.italic = src.italic !== undefined ? src.italic : target.italic
    target.underline = src.underline !== undefined ? src.underline : target.underline
    target.strike = src.strike !== undefined ? src.strike : target.strike
    target.href = src.href !== undefined ? src.href : target.href
    target.fontSize = src.fontSize !== undefined ? src.fontSize : target.fontSize
    target.fontSizeStyle = src.fontSizeStyle !== undefined ? src.fontSizeStyle : target.fontSizeStyle
    target.fontFamily = src.fontFamily !== undefined ? src.fontFamily : target.fontFamily
    target.backgroundColor = src.backgroundColor !== undefined ? src.backgroundColor : target.backgroundColor
  }

  static combine(style: TextStyleControl, cb: (style: TextStyleControl) => void) {
    const newStyle: TextStyleControl = {}
    TextStyle.combineStyle(newStyle, TextStyle.styleStack.peek())
    TextStyle.combineStyle(newStyle, style)
    TextStyle.styleStack.push(newStyle)
    cb(TextStyle.styleStack.peek())
    TextStyle.styleStack.pop()
  }

  static combineCssStyle(styleString: string, cb: (style: TextStyleControl) => void) {
    const newStyle: TextStyleControl = {}
    const fontSizeMatch = styleString.match(/(?:^|[\s;])font-size:\s*([^;]+)/)
    const colorMatch = styleString.match(/(?:^|[\s;])color:\s*([^;]+)/)
    const backgroundColorMatch = styleString.match(/(?:^|[\s;])background-color:\s*([^;]+)/)
    if (fontSizeMatch) {
      const fontSizeVal = fontSizeMatch[1].trim()
      if (fontSizeVal.endsWith('px')) {
        newStyle.fontSizeStyle = parseInt(fontSizeVal.replace('px', '')) || 16
      }
    }
    if (colorMatch) {
      newStyle.color = mapColors(colorMatch[1])
    }
    if (backgroundColorMatch) {
      newStyle.backgroundColor = mapColors(backgroundColorMatch[1])
    }
    TextStyle.combine(newStyle, cb)
  }

  static peek() {
    return TextStyle.styleStack.peek()
  }
}


export class GeneralNode {
  name: UINodeName
  content: string
  attribute: string
  styleControl: TextStyleControl = {}
  nestedRootNode?: UIRootNode[] // 用于tr和quote
  nestedGeneralNode?: GeneralNode[] // 用于td

  constructor(name: UINodeName, content: string, attribute = '') {
    this.name = name
    this.content = content
    this.attribute = attribute
  }

  style(style: TextStyleControl) {
    this.styleControl = style
    return this
  }
}

type RootLevelNode = UINodeName.Text | UINodeName.Quote | UINodeName.Code | UINodeName.Table | UINodeName.Div

class UINodeFactory {
  private blockList: UIRootNode[] = []
  private currentBlock: GeneralNode[] = []
  private alignment: TextAlign = TextAlign.Start
  currentBlockType: RootLevelNode = UINodeName.Text

  peek() {
    if (this.currentBlock.length > 0) {
      return this.currentBlock[this.currentBlock.length - 1]
    }
    return undefined
  }

  push(node: GeneralNode) {
    this.ensureBlockType(UINodeParentType[node.name])
    this.currentBlock.push(node)
  }

  private ensureBlockType(type: UINodeName.Text | UINodeName.Div | undefined) {
    if (type == undefined) {
      return
    }
    if (this.currentBlockType == null) {
      this.newBlock(type)
    } else {
      const currentType = this.currentBlockType != UINodeName.Div ? UINodeName.Text : UINodeName.Div
      if (currentType != type) {
        this.newBlock(type)
      }
    }
  }

  inherit() {
    const n = new UINodeFactory()
    n.alignment = this.alignment
    return n
  }

  withAlign(align: TextAlign, cb: () => void) {
    const restore = this.alignment
    this.newBlock()
    this.alignment = align
    cb()
    this.newBlock()
    this.alignment = restore
  }

  newBlock(type?: RootLevelNode) {
    if (this.currentBlock.length > 0) {
      this.blockList.push({
        type: this.currentBlockType,
        block: this.currentBlock,
        textAlign: this.alignment
      })
      this.currentBlock = []
    }
    this.currentBlockType = type || this.currentBlockType
  }

  finish() {
    this.newBlock()
    return this.blockList
  }
}

interface PostContent {
  node: UIRootNode[]
  imgUrl: string[]
}

export function PostContentParser(root: XMLParsed, imgUrl: string[]): PostContent {
  const rootPost: UINodeFactory = new UINodeFactory() // post = [node[], node[], ...]
  const italicStyle: TextStyleControl = {
    italic: FontStyle.Italic
  }
  const underlineStyle: TextStyleControl = {
    underline: true
  }
  const strikeStyle: TextStyleControl = {
    strike: true
  }
  const strongStyle: TextStyleControl = {
    weight: FontWeight.Bold
  }
  const ContentParser = (node: ElementNode | TextNode, post: UINodeFactory, listRowCounter: number = 1,
    listMode?: UINodeName.Ul | UINodeName.Ol) => {
    if (node.type == XMLNodeType.text) {
      post.push(new GeneralNode(UINodeName.Text, node.text).style(TextStyle.peek()))
      return
    }
    if (node.attributes && node.attributes['style']) {
      TextStyle.combineCssStyle(node.attributes['style'], () => {
        node.attributes!['style'] = ''
        ContentParser(node, post)
      })
      return
    }
    if (node.name == UINodeName.Div) {
      const divClass = node.attributes && node.attributes['class']
      const divId = node.attributes && node.attributes['id']
      if (divClass == 'quote') {
        node.elements?.forEach((n): void => ContentParser(n, post))
      } else if (divId?.startsWith('code_')) {
        post.newBlock(UINodeName.Code)
        node.elements?.forEach((n): void => ContentParser(n, post))
        post.newBlock(UINodeName.Text)
      } else {
        const align = node.attributes && node.attributes['align']
        if (align) {
          let alignment: TextAlign = TextAlign.Start
          if (align == 'left') {
            alignment = TextAlign.Start
          } else if (align == 'right') {
            alignment = TextAlign.End
          } else if (align == 'center') {
            alignment = TextAlign.Center
          } else if (align == 'justify') {
            alignment = TextAlign.JUSTIFY
          }
          post.withAlign(alignment, () => node.elements?.forEach((n): void => ContentParser(n, post)))
        } else {
          node.elements?.forEach((n): void => ContentParser(n, post))
        }
      }
    } else if (node.name == UINodeName.Quote) {
      post.newBlock(UINodeName.Quote)
      const quoteBuilder = post.inherit()
      node.elements?.forEach((n): void => ContentParser(n, quoteBuilder))
      const quoteNode = new GeneralNode(UINodeName.Quote, '')
      quoteNode.nestedRootNode = quoteBuilder.finish()
      post.push(quoteNode)
      post.newBlock(UINodeName.Text)
    } else if (node.name == UINodeName.Img) {
      if (node.attributes && node.attributes['src'] != undefined && node.attributes['src'].length > 0) {
        const imgSrc = node.attributes['src']
        // 只认新格式：带 smilieid 且 src 是相对表情路径
        if (node.attributes['smilieid'] != undefined && smilyPathOf(imgSrc) != undefined) {
          post.push(new GeneralNode(UINodeName.ImgSmily, imgSrc))
        } else {
          post.push(new GeneralNode(UINodeName.Img, imgSrc, imgUrl.length.toString()))
          imgUrl.push(imgSrc)
        }
      }
    } else if (node.name == UINodeName.Attach) {
      if (node.elements && node.elements.length > 0 && node.elements[0].type == XMLNodeType.text) {
        post.push(new GeneralNode(UINodeName.Attach, node.elements[0].text, node.elements[0].text))
      }
    } else if (node.name == UINodeName.P) {
      post.push(new GeneralNode(UINodeName.Br, ''))
      node.elements?.forEach((n): void => ContentParser(n, post))
      post.push(new GeneralNode(UINodeName.Br, ''))
    } else if (node.name == UINodeName.Br) {
      post.push(new GeneralNode(UINodeName.Br, ''))
    } else if (node.name == UINodeName.A) {
      let href = ''
      if (node.attributes && node.attributes['href']) {
        href = node.attributes['href']
      }
      if (href.length > 0) {
        const linkStyle: TextStyleControl = {
          href: href,
          underline: true
        }
        TextStyle.combine(linkStyle, () => {
          if (node.elements?.length == 0) {
            post.push(new GeneralNode(UINodeName.A, href, href).style(TextStyle.peek()))
          } else {
            node.elements?.forEach((n): void => ContentParser(n, post))
          }
        })
      }
    } else if (node.name == UINodeName.I) {
      if (node.attributes && node.attributes['class'] == 'pstatus') {
        if (node.elements && node.elements.length > 0 && node.elements[0].type == XMLNodeType.text) {
          post.push(new GeneralNode(UINodeName.IEdit, node.elements[0].text))
        }
      } else {
        TextStyle.combine(italicStyle, () => node.elements?.forEach((n): void => ContentParser(n, post)))
      }
    } else if (node.name == UINodeName.Em) {
      if (node.attributes && node.attributes['onclick']?.includes('copycode')) {
        // html中原本的复制代码按钮，不处理它，在Code块渲染逻辑内另外做复制按钮
      } else {
        TextStyle.combine(italicStyle, () => node.elements?.forEach((n): void => ContentParser(n, post)))
      }
    } else if (node.name == UINodeName.Strong) {
      TextStyle.combine(strongStyle, () => node.elements?.forEach((n): void => ContentParser(n, post)))
    } else if (node.name == UINodeName.U) {
      TextStyle.combine(underlineStyle, () => node.elements?.forEach((n): void => ContentParser(n, post)))
    } else if (node.name == UINodeName.Strike) {
      TextStyle.combine(strikeStyle, () => node.elements?.forEach((n): void => ContentParser(n, post)))
    } else if (node.name == UINodeName.Font) {
      let color: string | undefined = undefined
      let fontSize: number | undefined = undefined
      if (node.attributes) {
        if (node.attributes['color']) {
          color = mapColors(node.attributes['color'])
        }
        if (node.attributes['size']) {
          fontSize = parseInt(node.attributes['size'])
        }
      }
      const fontStyle: TextStyleControl = {
        color, fontSize
      }
      TextStyle.combine(fontStyle, () => node.elements?.forEach((n): void => ContentParser(n, post)))
    } else if (node.name == UINodeName.Ul) {
      post.push(new GeneralNode(UINodeName.Br, ''))
      let listStyle: UINodeName.Ul | UINodeName.Ol = UINodeName.Ul
      // web端样式
      // ul.litype_1 li {
      //   list-style-type: decimal;
      // }
      //
      // ul.litype_2 li {
      //   list-style-type: lower-alpha;
      // }
      //
      // ul.litype_3 li {
      //   list-style-type: upper-alpha;
      // }
      if (node.attributes && node.attributes['class'] == 'litype_1') {
        listStyle = UINodeName.Ol
      }
      let index = 1
      node.elements?.forEach((n): void => {
        if (n.type == XMLNodeType.element && n.name == UINodeName.Li) {
          ContentParser(n, post, index++, listStyle)
        }
      })
    } else if (node.name == UINodeName.Ol) {
      post.push(new GeneralNode(UINodeName.Br, ''))
      let index = 1
      node.elements?.forEach((n): void => {
        if (n.type == XMLNodeType.element && n.name == UINodeName.Li) {
          ContentParser(n, post, index++, UINodeName.Ol)
        }
      })
    } else if (node.name == UINodeName.Li) {
      if (post.peek()?.name != UINodeName.Br) {
        post.push(new GeneralNode(UINodeName.Br, ''))
      }
      if (listMode == UINodeName.Ul) {
        post.push(new GeneralNode(UINodeName.Text, '•', UINodeName.Ul).style(TextStyle.peek()))
      } else if (listMode == UINodeName.Ol) {
        TextStyle.combine({
          color: $r('sys.color.font_tertiary')
        }, (): void => post!.push(
          new GeneralNode(UINodeName.Text, listRowCounter + ' ', UINodeName.Ol).style(TextStyle.peek())))
      }
      node.elements?.forEach((n): void => ContentParser(n, post))
    } else if (node.name == UINodeName.Table) {
      post!.newBlock(UINodeName.Table)
      node.elements?.forEach((n): void => ContentParser(n, post))
      post.newBlock(UINodeName.Text)
    } else if (node.name == UINodeName.Tr) {
      const row: UINodeFactory = post.inherit()
      node.elements?.forEach((n): void => ContentParser(n, row))
      const rowNode = new GeneralNode(UINodeName.Tr, '')
      const parsed = row.finish()
      if (parsed.length > 0) {
        rowNode.nestedGeneralNode = parsed[0].block
      }
      post!.push(rowNode)
    } else if (node.name == UINodeName.Td) {
      const cellWidth = node.attributes && node.attributes['width'] ? node.attributes['width'] : ''
      const colspanAttr = node.attributes && node.attributes['colspan'] ? node.attributes['colspan'] : ''
      const cell: UINodeFactory = post.inherit()
      node.elements?.forEach((n): void => ContentParser(n, cell))
      const cellNode = new GeneralNode(UINodeName.Td, cellWidth, colspanAttr)
      cellNode.nestedRootNode = cell.finish()
      post!.push(cellNode)
    }
  }

  root.elements && root.elements.forEach((node): void => ContentParser(node, rootPost))
  const nodes = rootPost.finish()
  optimizeSpans(nodes)
  return {
    imgUrl,
    node: nodes
  }
}

export interface UIRootNode {
  quoteContinues?: boolean, // 仅渲染分段使用，非末段不留引用底部间距
  type: RootLevelNode,
  block: GeneralNode[],
  textAlign: TextAlign
}

export function isUnstyledTextNode(node: GeneralNode): boolean {
  return node.name == UINodeName.Text &&
    node.attribute.length == 0 &&
    node.styleControl.href == undefined &&
    node.styleControl.color == undefined &&
    node.styleControl.weight == undefined &&
    node.styleControl.italic == undefined &&
    node.styleControl.underline == undefined &&
    node.styleControl.strike == undefined &&
    node.styleControl.fontSize == undefined &&
    node.styleControl.fontSizeStyle == undefined &&
    node.styleControl.fontFamily == undefined &&
    node.styleControl.backgroundColor == undefined
}

export function cloneGeneralNode(node: GeneralNode): GeneralNode {
  const cloned = new GeneralNode(node.name, node.content, node.attribute)
  cloned.styleControl.color = node.styleControl.color
  cloned.styleControl.weight = node.styleControl.weight
  cloned.styleControl.italic = node.styleControl.italic
  cloned.styleControl.underline = node.styleControl.underline
  cloned.styleControl.strike = node.styleControl.strike
  cloned.styleControl.href = node.styleControl.href
  cloned.styleControl.fontSize = node.styleControl.fontSize
  cloned.styleControl.fontSizeStyle = node.styleControl.fontSizeStyle
  cloned.styleControl.fontFamily = node.styleControl.fontFamily
  cloned.styleControl.backgroundColor = node.styleControl.backgroundColor
  if (node.nestedRootNode) {
    cloned.nestedRootNode = cloneUIRootNodes(node.nestedRootNode)
  }
  if (node.nestedGeneralNode) {
    const nested: GeneralNode[] = []
    for (const child of node.nestedGeneralNode) {
      nested.push(cloneGeneralNode(child))
    }
    cloned.nestedGeneralNode = nested
  }
  return cloned
}

export function cloneUIRootNode(node: UIRootNode): UIRootNode {
  const block: GeneralNode[] = []
  for (const child of node.block) {
    block.push(cloneGeneralNode(child))
  }
  return {
    type: node.type,
    block,
    textAlign: node.textAlign
  }
}

export function cloneUIRootNodes(nodes: UIRootNode[]): UIRootNode[] {
  const result: UIRootNode[] = []
  for (const node of nodes) {
    result.push(cloneUIRootNode(node))
  }
  return result
}

export interface SpanStats {
  brFolded: number
  mergedPairs: number
  removed: number
}

function isPlainText(n: GeneralNode): boolean {
  return n.name == UINodeName.Text && !n.nestedRootNode && !n.nestedGeneralNode
}

function colorPart(v: ResourceColor): string {
  if (typeof v == 'string' || typeof v == 'number') {
    return '' + v
  }
  return JSON.stringify(v)
}

function styleKey(s: TextStyleControl): string {
  return (s.color === undefined ? 'u' : 'c' + colorPart(s.color)) + '\u0001' +
    (s.weight === undefined ? 'u' : 'w' + s.weight) + '\u0001' +
    (s.italic === undefined ? 'u' : 'i' + s.italic) + '\u0001' +
    (s.underline === undefined ? 'u' : 'd' + (s.underline ? '1' : '0')) + '\u0001' +
    (s.strike === undefined ? 'u' : 'k' + (s.strike ? '1' : '0')) + '\u0001' +
    (s.href === undefined ? 'u' : 'h' + s.href) + '\u0001' +
    (s.fontSize === undefined ? 'u' : 'f' + s.fontSize) + '\u0001' +
    (s.fontSizeStyle === undefined ? 'u' : 'fs' + s.fontSizeStyle) + '\u0001' +
    (s.fontFamily === undefined ? 'u' : 'fam' + s.fontFamily) + '\u0001' +
    (s.backgroundColor === undefined ? 'u' : 'bg' + colorPart(s.backgroundColor))
}

function nodeKey(n: GeneralNode): string | null {
  if (!isPlainText(n)) {
    return null
  }
  return styleKey(n.styleControl) + '\u0002' + n.attribute
}

function recurseBlocks(block: GeneralNode[] | undefined, fn: (blk: GeneralNode[]) => void): void {
  if (block === undefined || block.length == 0) {
    return
  }
  for (const node of block) {
    if (node.nestedRootNode) {
      for (const r of node.nestedRootNode) {
        recurseBlocks(r.block, fn)
      }
    }
    if (node.nestedGeneralNode) {
      recurseBlocks(node.nestedGeneralNode, fn)
    }
  }
  fn(block)
}

function foldPass(block: GeneralNode[], stats: SpanStats): void {
  let w = 0
  for (let r = 0; r < block.length; r++) {
    const b = block[r]
    if (w > 0 && b.name == UINodeName.Br && isPlainText(block[w - 1]) &&
      !block[w - 1].styleControl.href && block[w - 1].styleControl.backgroundColor !== CODE_BG) {
      block[w - 1].content += '\n'
      stats.brFolded++
      stats.removed++
      // 本身被折叠，不写入
    } else {
      block[w++] = b
    }
  }
  if (w < block.length) {
    block.splice(w, block.length - w)
  }
}

function mergePass(block: GeneralNode[], stats: SpanStats): void {
  if (block.length == 0) {
    return
  }
  const keys = new Array<string | null>(block.length)
  for (let i = 0; i < block.length; i++) {
    keys[i] = nodeKey(block[i])
  }
  let w = 0
  let i = 0
  while (i < block.length) {
    const cur = block[i]
    const k = keys[i]
    if (k !== null) {
      // 向后吞并所有同 key 的普通文本
      let j = i + 1
      while (j < block.length && keys[j] === k) {
        j++
        stats.mergedPairs++
        stats.removed++
      }
      if (j - i > 1) {
        const parts = new Array<string>(j - i)
        for (let t = i; t < j; t++) {
          parts[t - i] = block[t].content
        }
        cur.content = parts.join('')
      }
      block[w++] = cur
      i = j
    } else {
      block[w++] = cur
      i++
    }
  }
  if (w < block.length) {
    block.splice(w, block.length - w)
  }
}

// 启用优化的最小 block 长度：
// len<4 的 block 合计只贡献 5% 的节点减少却占 80% 的 block 数量，跳过可让 62% 的普通短帖零优化成本；
const OPT_MIN_LEN = 4

export function optimizeSpans(roots: UIRootNode[]): SpanStats {
  const stats: SpanStats = { brFolded: 0, mergedPairs: 0, removed: 0 }
  for (const root of roots) {
    recurseBlocks(root.block, (block: GeneralNode[]) => {
      if (block.length >= OPT_MIN_LEN) {
        foldPass(block, stats)
      }
    })
    recurseBlocks(root.block, (block: GeneralNode[]) => {
      if (block.length >= OPT_MIN_LEN) {
        mergePass(block, stats)
      }
    })
  }
  return stats
}


export class PostRenderItem {
  root?: UIRootNode = undefined
  images?: GridImage[] = undefined
}

// 120 Hz 真机上，约 300 字的中英混排可在一次列表预加载内完成。
// 分段号会写入阅读历史；屏幕宽度、字体和行距变化不应改变边界。
export const LONG_POST_TEXT_LENGTH = 1600
const PART_TARGET = 288
const PART_MIN = 128
const RICH_BLOCK_MIN = 32
const RICH_PART_LENGTH = 200
const RICH_PART_SPANS = 10

// 密集的富文本常由大量短 Span 组成。按整行累计字数和节点数，
// 链接、行内图片都保持完整，只用已有换行替换两个 Text 之间的边界。
function splitRichText(root: UIRootNode): UIRootNode[][] {
  const parts: UIRootNode[][] = []
  let block: GeneralNode[] = []
  let length = 0
  for (let i = 0; i < root.block.length; i++) {
    const node = root.block[i]
    // 链接后的 Br 不会被 foldPass 合并。连续 Br 只在最后一个处分段，
    // 避免 TextContentBuilder 跳过新段开头的 Br，导致空行丢失。
    if (node.name == UINodeName.Br && (length >= RICH_PART_LENGTH || block.length >= RICH_PART_SPANS) &&
      i + 1 < root.block.length && root.block[i + 1].name != UINodeName.Br) {
      parts.push([{ type: root.type, block, textAlign: root.textAlign }])
      block = []
      length = 0
      continue
    }
    if (node.name != UINodeName.Text || node.styleControl.href || !node.content) {
      block.push(node)
      length += node.content.length
      continue
    }
    const text = node.content
    let start = 0
    while (start < text.length) {
      const from = block.length >= RICH_PART_SPANS ? 0 : Math.max(0, RICH_PART_LENGTH - length)
      const end = text.indexOf('\n', start + from)
      if (end < 0 || (end == text.length - 1 &&
        (i == root.block.length - 1 || root.block[i + 1].name == UINodeName.Br))) {
        break
      }
      if (end > start) {
        block.push(new GeneralNode(node.name, text.slice(start, end), node.attribute).style(node.styleControl))
      }
      parts.push([{ type: root.type, block, textAlign: root.textAlign }])
      block = []
      length = 0
      start = end + 1
    }
    if (start < text.length) {
      block.push(start == 0 ? node :
        new GeneralNode(node.name, text.slice(start), node.attribute).style(node.styleControl))
      length += text.length - start
    }
  }
  if (parts.length > 0) {
    parts.push([{ type: root.type, block, textAlign: root.textAlign }])
  }
  return parts
}

function splitQuote(root: UIRootNode): UIRootNode[][] {
  if (root.block.length != 1) {
    return []
  }
  const quote = root.block[0]
  if (!quote.nestedRootNode) {
    return []
  }
  const parts = splitPostText(quote.nestedRootNode)
  return parts.map((part: UIRootNode[], i: number): UIRootNode[] => {
    const copy = new GeneralNode(quote.name, quote.content, quote.attribute).style(quote.styleControl)
    copy.nestedRootNode = part
    return [{ type: root.type, block: [copy], textAlign: root.textAlign, quoteContinues: i < parts.length - 1 }]
  })
}

// 只在长正文已有的硬换行处分段，保留原始节点供搜索、自由复制、长截图使用。
export function splitPostText(nodes: UIRootNode[]): UIRootNode[][] {
  const parts: UIRootNode[][] = []
  let part: UIRootNode[] = []
  for (const root of nodes) {
    let sections: UIRootNode[][] | undefined = undefined
    if (root.type == UINodeName.Quote) {
      sections = splitQuote(root)
    } else if (root.type == UINodeName.Text && root.block.length >= RICH_BLOCK_MIN) {
      sections = splitRichText(root)
    }
    if (sections && sections.length > 0) {
      if (part.length > 0) {
        parts.push(part)
        part = []
      }
      for (const section of sections) {
        parts.push(section)
      }
      continue
    }
    if (root.type != UINodeName.Text) {
      part.push(root)
      continue
    }
    let block: GeneralNode[] = []
    for (const node of root.block) {
      const text = node.content
      if (node.name != UINodeName.Text || node.styleControl.href || text.length < LONG_POST_TEXT_LENGTH) {
        block.push(node)
        continue
      }
      let start = 0
      while (text.length - start > PART_TARGET + PART_MIN) {
        let end = text.lastIndexOf('\n', start + PART_TARGET)
        if (end < start + PART_MIN) {
          // 超长单行不能硬切；继续寻找下一处换行，后面的段落仍可按需加载。
          end = text.indexOf('\n', start + PART_TARGET)
          if (end < 0 || text.length - end <= PART_MIN) {
            break
          }
        }
        block.push(new GeneralNode(node.name, text.slice(start, end), node.attribute).style(node.styleControl))
        part.push({ type: root.type, block, textAlign: root.textAlign })
        parts.push(part)
        part = []
        block = []
        start = end + 1
      }
      block.push(new GeneralNode(node.name, text.slice(start), node.attribute).style(node.styleControl))
    }
    part.push({ type: root.type, block, textAlign: root.textAlign })
  }
  if (parts.length > 0 && part.length > 0) {
    parts.push(part)
  }
  return parts
}

function isImageOnlyBlock(node: UIRootNode): boolean {
  if (node.type != UINodeName.Div || node.block.length == 0) {
    return false
  }
  for (const blockNode of node.block) {
    if (blockNode.name != UINodeName.Img || !blockNode.content) {
      return false
    }
  }
  return true
}

function isBlankBlock(node: UIRootNode): boolean {
  if (node.type != UINodeName.Text || node.block.length == 0) {
    return false
  }
  for (const blockNode of node.block) {
    if (blockNode.name == UINodeName.Br) {
      continue
    }
    if (blockNode.name == UINodeName.Text && blockNode.content.trim().length == 0) {
      continue
    }
    return false
  }
  return true
}

/**
 * 帖子里的图片通常被 <br /> 分隔，解析后每张图各占一个 Div 块，块之间夹着只含换行/空白的 Text 块。
 * 因此在节点列表层面把「连续的图片块 + 空白分隔块」聚合成一个图片段交给瀑布流；数量不足 minCount 时保持原样。
 */
export function groupPostNodes(nodes: UIRootNode[], columns: number, minCount: number): PostRenderItem[] {
  const items: PostRenderItem[] = []
  let index = 0
  while (index < nodes.length) {
    const images: GridImage[] = []
    let lastImageBlock = index - 1
    if (columns > 1 && isImageOnlyBlock(nodes[index])) {
      let cursor = index
      while (cursor < nodes.length) {
        const node = nodes[cursor]
        if (isImageOnlyBlock(node)) {
          for (const blockNode of node.block) {
            const image: GridImage = {
              url: blockNode.content,
              index: parseInt(blockNode.attribute)
            }
            images.push(image)
          }
          lastImageBlock = cursor
          cursor++
        } else if (isBlankBlock(node)) {
          cursor++
        } else {
          break
        }
      }
    }
    if (images.length >= minCount) {
      const item = new PostRenderItem()
      item.images = images
      items.push(item)
      index = lastImageBlock + 1
    } else {
      const item = new PostRenderItem()
      item.root = nodes[index]
      items.push(item)
      index++
    }
  }
  return items
}

@Builder
export function ThreadPostUINodeRender(param: ThreadPostUINodeRenderParam) {
  if (param.imageRun !== undefined) {
    PostImageGrid({
      images: param.imageRun!,
      columns: param.imageWaterfallColumns,
      lazyLoad: param.lazyLoadImage,
      onImgClick: param.onImgClick
    })
  } else if (param.uiRoot.type == UINodeName.Text) {
    Text() {
      ForEach(param.uiRoot.block,
        (node: GeneralNode, index: number) => TextContentBuilder(node, index, param.onLinkClick,
          FontSizeEnum[param.fontSize], param.fontSizeOverride, param.appTheme.fontEmphasize,
          param.adjustColorForDarkMode, param.contentTextColor, param.ignorePostColor),
        (node: GeneralNode, index: number) => index.toString())
    }.width('100%')
    .copyOption(param.copyOption)
    .textAlign(param.uiRoot.textAlign)
    .lineSpacing({
      value: param.lineSpace,
      unit: LengthUnit.VP
    })
  } else if (param.uiRoot.type == UINodeName.Quote) {
    Column() {
      ForEach(param.uiRoot.block,
        (node: GeneralNode, index: number) => {
          NestedNodesBuilder(node, param)
        },
        (node: GeneralNode, index: number) => index.toString())
    }
    .width('100%')
    .borderColor(param.appTheme.themeColorDarken)
    .borderWidth({ left: 4 })
    .margin({ bottom: param.uiRoot.quoteContinues ? 0 : 4 })
    .padding({ left: 8, bottom: param.uiRoot.quoteContinues ? 0 : 4 })
  } else if (param.uiRoot.type == UINodeName.Div) {
    Column({ space: 8 }) {
      ForEach(param.uiRoot.block, (node: GeneralNode) => {
        if (node.name == UINodeName.Img && node.content) {
          ImageContainer({
            src: node.content,
            lazyLoad: param.lazyLoadImage,
            onImgClick: () => param.onImgClick(node.content, parseInt(node.attribute))
          })
        } else if (node.name == UINodeName.IEdit) {
          Text(node.content)
            .textAlign(TextAlign.Start)
            .width('100%')
            .fontStyle(FontStyle.Italic)
            .opacity(0.7)
            .fontSize(FontSizeEnum[param.fontSize].vp15)
        } else if (node.name == UINodeName.Attach) {
          if (param.getAttachInfo(node.attribute) !== undefined) {
            ThreadPostAttachmentItem({
              attach: param.getAttachInfo(node.attribute),
              appTheme: param.appTheme,
              fontSize: param.fontSize
            })
          }
        }
      }, (node: GeneralNode, index: number) => index.toString())
    }.width('100%')
    .alignItems(HorizontalAlign.Start)
  } else if (param.uiRoot.type == UINodeName.Code) {
    Column() {
      Row() {
        Text("代码").fontSize(FontSizeEnum[param.fontSize].vp16).fontColor(param.appTheme.fontSecondary)
        Text("复制").fontSize(FontSizeEnum[param.fontSize].vp16).fontColor(param.appTheme.fontEmphasize).opacity(.8)
          .onClick(() => {
            let code = ''
            for (const node of param.uiRoot.block) {
              if (node.name == UINodeName.Text) {
                if (!node.attribute) { // 对于用作代码行号的Ol节点，它们的node.name也为Text，但node.attribute为Ol，需要排除
                  code += node.content
                }
              } else if (node.name == UINodeName.Br) {
                code += '\n'
              }
            }

            CopyText(code, "代码已复制")
          })
      }.justifyContent(FlexAlign.SpaceBetween)
      .width('100%')

      Divider().margin({
        top: 4,
        bottom: 4
      })
      Text() {
        ForEach(param.uiRoot.block,
          (node: GeneralNode, index: number) => TextContentBuilder(node, index, param.onLinkClick,
            FontSizeEnum[param.fontSize], param.fontSizeOverride, param.appTheme.fontEmphasize,
            param.adjustColorForDarkMode, param.contentTextColor, param.ignorePostColor),
          (node: GeneralNode, index: number) => index.toString())
      }
      .width('100%')
      .wordBreak(WordBreak.BREAK_ALL)
      .fontFeature('"ss01" on')
      .copyOption(param.copyOption)
      .textAlign(param.uiRoot.textAlign)
    }.width('100%')
    .border({
      color: param.appTheme.fontPrimary,
      width: 1,
      radius: 6
    })
    .padding(12)
    .backgroundColor(param.appTheme.isDark ? '#32ffffff' : '#45b1b1b1')
  } else if (param.uiRoot.type == UINodeName.Table) {
    Scroll() {
      Column() {
        ForEach(param.uiRoot.block,
          (node: GeneralNode, index: number) => {
            if (node.name == UINodeName.Tr && node.nestedGeneralNode) {
              TableRowBuilder(node.nestedGeneralNode, param,
                tableColumnWidths(param.uiRoot.block, param.fontSize))
            }
          }, (node: GeneralNode, index: number) => index.toString())
      }.constraintSize({
        minWidth: '100%'
      }).alignItems(HorizontalAlign.Start)
      .margin({
        bottom: 20
      })
    }.scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.On)
    .nestedScroll({
      scrollForward: NestedScrollMode.SELF_ONLY,
      scrollBackward: NestedScrollMode.SELF_ONLY
    })
    .width('100%')
  }
}

@Builder
function TableRowBuilder(block: GeneralNode[], param: ThreadPostUINodeRenderParam, widths: number[]) {
  RowSplit() {
    ForEach(block, (node: GeneralNode, index: number) => {
      if (node.name === UINodeName.Td) {
        Column() {
          NestedNodesBuilder(node, param)
        }
        .width(tableCellSpanWidth(block, index, widths))
        .padding(TABLE_CELL_PADDING)
      }
    }, (node: GeneralNode, index: number) => index.toString())
  }.border({
    color: $r('sys.color.font_tertiary'),
    width: 1
  }).resizeable(false)
  .hitTestBehavior(HitTestMode.None)
}

const TABLE_CELL_PADDING = 4
const TABLE_MIN_COLUMN_EM = 1.5

class TableTextMeasure {
  longestLine: number = 0
  currentLine: number = 0

  endLine(): void {
    if (this.currentLine > this.longestLine) {
      this.longestLine = this.currentLine
    }
    this.currentLine = 0
  }
}

function tableCharWidthEm(code: number): number {
  if (code == 0xA0) {
    return 0.5
  }
  if (code == 0x20 || code == 0x09) {
    return 0.35
  }
  if ((code >= 0x1100 && code <= 0x115F) || (code >= 0x2E80 && code <= 0xA4CF) ||
    (code >= 0xAC00 && code <= 0xD7A3) || (code >= 0xF900 && code <= 0xFAFF) ||
    (code >= 0xFE30 && code <= 0xFE6F) || (code >= 0xFF00 && code <= 0xFF60) ||
    (code >= 0xFFE0 && code <= 0xFFE6)) {
    return 1
  }
  return 0.55
}

function measureInlineEm(nodes: GeneralNode[], measure: TableTextMeasure): void {
  for (const node of nodes) {
    if (node.name == UINodeName.Text || node.name == UINodeName.A || node.name == UINodeName.IEdit) {
      for (let i = 0; i < node.content.length; i++) {
        const code = node.content.charCodeAt(i)
        if (code == 0x0A) {
          measure.endLine()
        } else {
          measure.currentLine += tableCharWidthEm(code)
        }
      }
    } else if (node.name == UINodeName.Br) {
      measure.endLine()
    } else if (node.name == UINodeName.Img) {
      measure.currentLine += 3
    } else if (node.name == UINodeName.ImgSmily) {
      measure.currentLine += 1.2
    } else if (node.name == UINodeName.Attach) {
      measure.currentLine += node.content.length
    }
  }
}

function measureRootsEm(roots: UIRootNode[], measure: TableTextMeasure): void {
  for (const root of roots) {
    if (root.type == UINodeName.Text || root.type == UINodeName.Code) {
      measureInlineEm(root.block, measure)
      measure.endLine()
    } else if (root.type == UINodeName.Quote || root.type == UINodeName.Div) {
      for (const node of root.block) {
        if (node.nestedRootNode) {
          measureRootsEm(node.nestedRootNode, measure)
        } else {
          const single: GeneralNode[] = [node]
          measureInlineEm(single, measure)
        }
      }
      measure.endLine()
    } else if (root.type == UINodeName.Table) {
      measure.currentLine += 10
      measure.endLine()
    }
  }
}

/** 估算单元格内容所需宽度（以正文字号为单位），取最宽的一行 */
function tableCellContentEm(node: GeneralNode): number {
  if (!node.nestedRootNode) {
    return 0
  }
  const measure = new TableTextMeasure()
  measureRootsEm(node.nestedRootNode, measure)
  measure.endLine()
  return measure.longestLine
}

function tableExplicitCellWidth(node: GeneralNode, fontSize: FontSizeIndex): number {
  if (node.content.length == 0 || node.content.includes('%')) {
    return -1
  }
  const width = parseFloat(node.content)
  if (isNaN(width) || width <= 0) {
    return -1
  }
  return width * 16 / 14 * FontSizeEnum[fontSize].ratio
}

/** td 的 colspan 解析结果，记录在 GeneralNode.attribute 上 */
function tableCellColspan(node: GeneralNode): number {
  if (node.attribute.length == 0) {
    return 1
  }
  const colspan = parseInt(node.attribute)
  return isNaN(colspan) || colspan < 1 ? 1 : colspan
}

/** 计算整张表格的列宽：列宽跨行一致，colspan 跨列，首列保持内容宽度、剩余空间留给内容较长的列 */
function tableColumnWidths(rows: GeneralNode[], fontSize: FontSizeIndex): number[] {
  let columnCount = 0
  for (const row of rows) {
    if (row.name != UINodeName.Tr) {
      continue
    }
    const rowCells = row.nestedGeneralNode
    if (!rowCells) {
      continue
    }
    let count = 0
    for (const cell of rowCells) {
      if (cell.name == UINodeName.Td) {
        count += tableCellColspan(cell)
      }
    }
    if (count > columnCount) {
      columnCount = count
    }
  }
  if (columnCount == 0) {
    return []
  }
  const emVp = FontSizeEnum[fontSize].vp16
  const explicit: number[] = []
  const natural: number[] = []
  for (let i = 0; i < columnCount; i++) {
    explicit.push(-1)
    natural.push(TABLE_MIN_COLUMN_EM)
  }
  for (const row of rows) {
    if (row.name != UINodeName.Tr) {
      continue
    }
    const rowCells = row.nestedGeneralNode
    if (!rowCells) {
      continue
    }
    let column = 0
    for (const cell of rowCells) {
      if (cell.name != UINodeName.Td) {
        continue
      }
      if (tableCellColspan(cell) == 1 && column < columnCount) {
        const explicitWidth = tableExplicitCellWidth(cell, fontSize)
        if (explicitWidth > 0) {
          if (explicitWidth > explicit[column]) {
            explicit[column] = explicitWidth
          }
        } else {
          const contentEm = tableCellContentEm(cell)
          if (contentEm > natural[column]) {
            natural[column] = contentEm
          }
        }
      }
      column += tableCellColspan(cell)
    }
  }
  const widths: number[] = []
  for (let i = 0; i < columnCount; i++) {
    widths.push(explicit[i] >= 0 ? explicit[i] : natural[i] * emVp + TABLE_CELL_PADDING * 2)
  }
  for (const row of rows) {
    if (row.name != UINodeName.Tr) {
      continue
    }
    const rowCells = row.nestedGeneralNode
    if (!rowCells) {
      continue
    }
    let column = 0
    for (const cell of rowCells) {
      if (cell.name != UINodeName.Td) {
        continue
      }
      const span = tableCellColspan(cell)
      if (span > 1) {
        let required = tableCellContentEm(cell) * emVp + TABLE_CELL_PADDING * 2
        const explicitWidth = tableExplicitCellWidth(cell, fontSize)
        if (explicitWidth > required) {
          required = explicitWidth
        }
        let current = 0
        for (let i = column; i < column + span && i < columnCount; i++) {
          current += widths[i]
        }
        const lastColumn = Math.min(column + span, columnCount) - 1
        if (required > current && lastColumn >= 0) {
          widths[lastColumn] += required - current
        }
      }
      column += span
    }
  }
  return widths
}

function tableCellSpanWidth(cells: GeneralNode[], index: number, widths: number[]): number {
  let column = 0
  for (let i = 0; i < index && i < cells.length; i++) {
    column += tableCellColspan(cells[i])
  }
  const cell = cells[index]
  const span = tableCellColspan(cell)
  let total = 0
  for (let i = column; i < column + span && i < widths.length; i++) {
    total += widths[i]
  }
  return total
}

@Builder
function NestedNodesBuilder(node: GeneralNode, param: ThreadPostUINodeRenderParam) {
  if (node.nestedRootNode) {
    ForEach(node.nestedRootNode, (nested: UIRootNode, index: number) => {
      ThreadPostUINodeRender({
        uiRoot: nested,
        appTheme: param.appTheme,
        fontSize: param.fontSize,
        lineSpace: param.lineSpace,
        fontSizeOverride: param.fontSizeOverride,
        copyOption: param.copyOption,
        onLinkClick: param.onLinkClick,
        onImgClick: param.onImgClick,
        getAttachInfo: param.getAttachInfo,
        lazyLoadImage: param.lazyLoadImage,
        imageWaterfallColumns: param.imageWaterfallColumns,
        adjustColorForDarkMode: param.adjustColorForDarkMode,
        contentTextColor: param.contentTextColor,
        ignorePostColor: param.ignorePostColor
      })
    })
  }
}

@Builder
function TextContentBuilder(node: GeneralNode, index: number, onLinkClick: (href: string) => void, fontSize: FontSize,
  fontSizeOverride: FontSizeOverride, fontEmphasizeColor: ResourceColor = $r('sys.color.font_emphasize'),
  adjustColorForDarkMode: boolean = false, contentTextColor: ResourceColor = $r('sys.color.font_primary'),
  ignorePostColor: boolean = false) {
  if (node.name == UINodeName.Text) {
    // 无底色时不设置透明背景。重建 Span 会产生新的背景分组 ID，使相同内容无法复用排版缓存。
    // 背景色只能直连：走 attributeModifier 时重渲染会进 ArkTextBackGroundStyle.isEqual，读 radius.topLeft 崩溃
    if (node.styleControl.backgroundColor !== undefined) {
      if (node.styleControl.href) {
        Span(node.content)
          .textBackgroundStyle({ color: node.styleControl.backgroundColor })
          .attributeModifier(new applyTextStyle(node.styleControl, fontSize, fontSizeOverride, fontEmphasizeColor,
            adjustColorForDarkMode, contentTextColor, ignorePostColor))
          .onClick(() => {
            onLinkClick(node.styleControl.href!)
          })
      } else {
        Span(node.content)
          .textBackgroundStyle({ color: node.styleControl.backgroundColor })
          .attributeModifier(new applyTextStyle(node.styleControl, fontSize, fontSizeOverride, fontEmphasizeColor,
            adjustColorForDarkMode, contentTextColor, ignorePostColor))
      }
    } else if (node.styleControl.href) {
      Span(node.content)
        .attributeModifier(new applyTextStyle(node.styleControl, fontSize, fontSizeOverride, fontEmphasizeColor,
          adjustColorForDarkMode, contentTextColor, ignorePostColor))
        .onClick(() => {
          onLinkClick(node.styleControl.href!)
        })
    } else {
      Span(node.content)
        .attributeModifier(new applyTextStyle(node.styleControl, fontSize, fontSizeOverride, fontEmphasizeColor,
          adjustColorForDarkMode, contentTextColor, ignorePostColor))
    }
  } else if (node.name == UINodeName.ImgSmily) {
    ImageSmily({
      src: node.content
    })
  } else if (node.name == UINodeName.Br && index != 0) {
    Span('\n')
  }
}


export class applyTextStyle implements AttributeModifier<SpanAttribute> {
  style: TextStyleControl
  fontSize: FontSize
  fontSizeOverride: FontSizeOverride
  emphasizeColor: ResourceColor
  adjustColorForDarkMode: boolean
  contentTextColor: ResourceColor
  ignorePostColor: boolean

  constructor(style: TextStyleControl, fontSize: FontSize, fontSizeUniform: FontSizeOverride,
    fontEmphasizeColor: ResourceColor, adjustColorForDarkMode: boolean = false,
    contentTextColor: ResourceColor = $r('sys.color.font_primary'), ignorePostColor: boolean = false) {
    this.style = style
    this.fontSize = fontSize
    this.fontSizeOverride = fontSizeUniform
    this.emphasizeColor = fontEmphasizeColor
    this.adjustColorForDarkMode = adjustColorForDarkMode
    this.contentTextColor = contentTextColor
    this.ignorePostColor = ignorePostColor
  }

  // private resolveBackgroundColor(): ResourceColor | undefined {
  //   return this.style.backgroundColor
  // }

  private resolveTextColor(): ResourceColor | undefined {
    if (this.style.color != undefined) {
      // 帖文指定的颜色（字符串色值）在“不变色”时统一换成用户设置的文字颜色
      if (this.ignorePostColor && typeof this.style.color == 'string') {
        return this.contentTextColor
      }
      if (this.adjustColorForDarkMode && typeof this.style.color == 'string' &&
        this.style.backgroundColor == undefined) {
        return adjustTextColorForDarkMode(this.style.color)
      }
      return this.style.color
    }
    if (this.style.href) {
      return this.emphasizeColor
    }
    return this.contentTextColor
  }

  applyNormalAttribute(instance: SpanAttribute): void {
    const style = this.style
    const color = this.resolveTextColor()
    // const backgroundColor = this.resolveBackgroundColor()
    if (style.weight) {
      instance.fontWeight(style.weight)
    }
    if (color) {
      instance.fontColor(color)
    }
    if (style.italic) {
      instance.fontStyle(style.italic)
    }
    if (style.fontFamily) {
      instance.fontFamily(style.fontFamily)
    }
    if (style.underline) {
      instance.decoration({
        type: TextDecorationType.Underline,
        color: color || this.emphasizeColor
      })
    }
    if (style.strike) {
      instance.decoration({
        type: TextDecorationType.LineThrough,
        color: color || this.emphasizeColor
      })
    } // TODO: API20 新增文本装饰线样式，支持对文本设置删除线和下划线。（但是需要属性字符串而不是span作为组件，先挂着） https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-universal-styled-string#constructor20
    // if (backgroundColor) {
    //   instance.textBackgroundStyle({
    //     color: backgroundColor
    //   })
    // }
    let fontSize: number
    switch (style.fontSize) {
      case 1:
        fontSize = this.fontSize.vp12
        break
      case 2:
        fontSize = this.fontSize.vp13
        break
      case 3:
        fontSize = this.fontSize.vp16
        break
      case 4:
        fontSize = this.fontSize.vp18
        break
      case 5:
        fontSize = this.fontSize.vp24
        break
      case 6:
        fontSize = this.fontSize.vp32
        break
      case 7:
        fontSize = this.fontSize.vp48
        break
      default:
        fontSize = this.fontSize.vp16
        break
    }
    if (style.fontSizeStyle) {
      fontSize = style.fontSizeStyle * this.fontSize.ratio
    }
    if (this.fontSizeOverride == FontSizeOverride.ignoreAll) {
      fontSize = this.fontSize.vp16
    } else if (this.fontSizeOverride == FontSizeOverride.ignoreSmall) {
      fontSize = this.fontSize.vp16 > fontSize ? this.fontSize.vp16 : fontSize
    }
    instance.fontSize(fontSize)
  }
}
